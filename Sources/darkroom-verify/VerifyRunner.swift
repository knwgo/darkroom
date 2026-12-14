import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import Metal
import DarkroomCore

func check(_ condition: Bool, _ message: String) throws {
    if !condition {
        throw NSError(domain: "DarkroomVerify", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

func checkEqual<T: FloatingPoint>(_ a: T, _ b: T, accuracy: T, _ message: String) throws {
    if abs(a - b) > accuracy {
        throw NSError(domain: "DarkroomVerify", code: 1, userInfo: [NSLocalizedDescriptionKey: "\(message): \(a) != \(b)"])
    }
}

func XCTUnwrapCompat<T>(_ val: T?, _ message: String = "Unexpected nil") throws -> T {
    guard let v = val else {
        throw NSError(domain: "DarkroomVerify", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
    return v
}

@main
struct VerifyRunner {
    static func main() throws {
        if try ContactSheetRunner.runIfRequested(args: Array(CommandLine.arguments.dropFirst())) {
            return
        }
        print("=== Running darkroom verification suite ===")

        // 1. RAW-only validation
        let valid = ["photo.NEF", "shot.nef", "sony.ARW", "canon.CR3", "leica.DNG", "fuji.RAF"]
        for name in valid {
            try check(RAWLoader.isSupportedRAW(url: URL(fileURLWithPath: "/tmp/\(name)")), "\(name) should be accepted")
        }
        let invalid = ["photo.jpg", "image.PNG", "live.heic", "scan.tiff", "noext"]
        for name in invalid {
            try check(!RAWLoader.isSupportedRAW(url: URL(fileURLWithPath: "/tmp/\(name)")), "\(name) should be rejected")
        }
        let portraitDims = RAWLoader.orientedDimensions(rawWidth: 6000, rawHeight: 4000, orientation: 6)
        let landscapeDims = RAWLoader.orientedDimensions(rawWidth: 6000, rawHeight: 4000, orientation: 1)
        try check(portraitDims.width == 4000 && portraitDims.height == 6000, "EXIF orientation 6 swaps sensor dimensions to upright portrait")
        try check(landscapeDims.width == 6000 && landscapeDims.height == 4000, "EXIF orientation 1 preserves landscape dimensions")

        let squareCropGeo = GeometrySettings(cropX: 1.0 / 6.0, cropY: 0.0, cropWidth: 2.0 / 3.0, cropHeight: 1.0, aspectRatio: .ratio1x1)
        let reqDecode = RenderEngine.requiredSourceLongEdge(sourceWidth: 6000, sourceHeight: 4000, geometry: squareCropGeo, targetMaxLongEdge: 2048)
        try check(reqDecode == 3072, "1:1 crop on 6000x4000 for 2048px target requires 3072px source decode (got \(String(describing: reqDecode)))")
        let sqOutDims = RenderEngine.computeOutputDimensions(sourceWidth: 3072, sourceHeight: 2048, geometry: squareCropGeo, targetMaxLongEdge: 2048)
        try check(sqOutDims.width == 2048 && sqOutDims.height == 2048, "Decoded 3072x2048 produces exact 2048x2048 1:1 export (got \(sqOutDims))")

        var rotCropGeo = GeometrySettings(rotationSteps90: 0, cropX: 0.10, cropY: 0.20, cropWidth: 0.50, cropHeight: 0.30, aspectRatio: .ratio3x2)
        rotCropGeo.rotate90(clockwise: true)
        try check(
            rotCropGeo.rotationSteps90 == 1
                && abs(rotCropGeo.cropX - 0.50) < 1e-5
                && abs(rotCropGeo.cropY - 0.10) < 1e-5
                && abs(rotCropGeo.cropWidth - 0.30) < 1e-5
                && abs(rotCropGeo.cropHeight - 0.50) < 1e-5,
            "rotate90(clockwise: true) transforms active crop box accurately (\(rotCropGeo))"
        )
        rotCropGeo.rotate90(clockwise: false)
        try check(
            rotCropGeo.rotationSteps90 == 0
                && abs(rotCropGeo.cropX - 0.10) < 1e-5
                && abs(rotCropGeo.cropY - 0.20) < 1e-5,
            "rotate90 CW + CCW round-trips crop box"
        )
        print("[PASS] 1. RAWLoader.isSupportedRAW, EXIF orientation & crop geometry math")

        // 2. SplineCurve
        let identity = [CurvePoint(x: 0, y: 0), CurvePoint(x: 1, y: 1)]
        for i in 0...10 {
            let x = Float(i) / 10.0
            try checkEqual(SplineCurve.evaluate(points: identity, at: x), x, accuracy: 1e-5, "Identity curve")
        }
        let sCurve = [
            CurvePoint(x: 0.0, y: 0.0),
            CurvePoint(x: 0.25, y: 0.18),
            CurvePoint(x: 0.75, y: 0.84),
            CurvePoint(x: 1.0, y: 1.0)
        ]
        var prev: Float = -1.0
        for i in 0...100 {
            let x = Float(i) / 100.0
            let y = SplineCurve.evaluate(points: sCurve, at: x)
            try check(y >= prev - 1e-5, "S-curve monotonicity at x=\(x)")
            prev = y
        }
        print("[PASS] 2. SplineCurve identity & monotonicity")

        // 3. LUTParser (.cube 3D, .cube 1D, .3dl)
        let cube3D = """
        TITLE "Test Cube"
        LUT_3D_SIZE 2
        0.0 0.0 0.0
        1.0 0.0 0.0
        0.0 1.0 0.0
        1.0 1.0 0.0
        0.0 0.0 1.0
        1.0 0.0 1.0
        0.0 1.0 1.0
        1.0 1.0 1.0
        """
        let lut3d = try LUTParser.parseCube(cube3D)
        try check(lut3d.size == 2 && lut3d.data.count == 8, "3D .cube size")
        try checkEqual(lut3d.data[1].x, 1.0, accuracy: 1e-5, "3D .cube R=1")

        let cube1D = """
        TITLE "Test 1D"
        LUT_1D_SIZE 3
        0.0 0.0 0.0
        0.5 0.4 0.6
        1.0 1.0 1.0
        """
        let lut1d = try LUTParser.parseCube(cube1D)
        try check(lut1d.size == 33 && lut1d.data.count == 33 * 33 * 33, "1D .cube conversion")

        let content3dl = """
        0 1023
        0 0 0
        0 0 1023
        0 1023 0
        0 1023 1023
        1023 0 0
        1023 0 1023
        1023 1023 0
        1023 1023 1023
        """
        let lut3dl = try LUTParser.parse3DL(content3dl)
        try check(lut3dl.size == 2 && lut3dl.data.count == 8, "3DL size")
        try checkEqual(lut3dl.data[1].x, 1.0, accuracy: 1e-4, "3DL R=1")
        print("[PASS] 3. LUTParser (.cube 3D, .cube 1D, .3dl)")

        // 4. BuiltinFilmLUTs
        try check(BuiltinFilmLUTs.allPresets.count == 5, "5 built-in presets")
        for preset in BuiltinFilmLUTs.allPresets {
            let lut = preset.lut
            try check(lut.size == 33 && lut.data.count == 33 * 33 * 33, "Preset \(preset.id) size 33^3")
            for e in lut.data {
                try check(e.x >= 0 && e.x <= 1 && e.y >= 0 && e.y <= 1 && e.z >= 0 && e.z <= 1, "Preset \(preset.id) range")
            }
        }
        print("[PASS] 4. BuiltinFilmLUTs (5 presets, 33^3)")

        // 5. Curated 24-Stock Bundled .dlut Catalog & B&W Neutrality (zero HaldCLUT/ dependency)
        let catalog = CuratedFilmCatalog()
        try check(CuratedFilmCatalog.allStocks.count == 49, "CuratedFilmCatalog has 49 stocks")
        for stock in CuratedFilmCatalog.allStocks {
            let lut = catalog.loadLUT(for: stock.id)
            try check(lut != nil && (lut?.size ?? 0) == 48, "Curated bundled .dlut \(stock.code) (\(stock.name)) size 48")
            if stock.category == .blackAndWhite, let bwData = lut?.data {
                for i in stride(from: 0, to: bwData.count, by: 257) {
                    let v = bwData[i]
                    try check(abs(v.x - v.y) < 1e-4 && abs(v.y - v.z) < 1e-4, "B&W stock \(stock.code) must be pure monochrome")
                }
            }
            if stock.brand == "Darkroom", let lut = lut {
                let n = lut.size
                for i in 0..<n {
                    let idx = i + i * n + i * n * n
                    let v = lut.data[idx]
                    try check(abs(v.x - v.y) < 1e-4 && abs(v.y - v.z) < 1e-4, "Darkroom stock \(stock.code) must preserve neutral gray axis")
                }
            }
        }
        print("[PASS] 5. CuratedFilmCatalog (49 stocks: 3 Darkroom neutral + 46 bundled .dlut, size 48)")

        // 6. Orthogonal BlindDevelopRecipe Probabilities
        var sawLeakOnly = false, sawDustOnly = false, sawUnevenOnly = false, sawClean = false
        for i in 1...200 {
            let r = BlindDevelopRecipe.generate(editionNumber: i, seed: UInt32(i * 7919))
            let hasLeak = r.leakIntensity > 0.001
            let hasDust = r.dustCount > 0
            let hasFiber = r.fiberCount > 0
            let hasUneven = r.unevenStrength > 0.001
            if hasLeak && !hasDust { sawLeakOnly = true }
            if hasDust && !hasLeak { sawDustOnly = true }
            if hasUneven && !hasLeak { sawUnevenOnly = true }
            if !hasLeak && !hasDust && !hasFiber && !hasUneven && r.scratchCount == 0 { sawClean = true }
        }
        try check(sawLeakOnly && sawDustOnly && sawUnevenOnly && sawClean, "Orthogonal probabilities produce independent combinations")
        let sampleRecipe = BlindDevelopRecipe.generate(editionNumber: 12, seed: 0x7F3A9C1B)
        let sampleStamp = sampleRecipe.exifStamp(filmStockName: "Kodak Portra 400")
        try check(
            sampleStamp.hasPrefix("DARKROOM LAB | Edition #0012 | ")
                && sampleStamp.contains(" | Stock: Kodak Portra 400 | Print: ")
                && sampleStamp.hasSuffix(" | Seed 7F3A-9C1B"),
            "EXIF stamp formatting: \(sampleStamp)"
        )
        print("[PASS] 6. BlindDevelopRecipe orthogonal probabilities & EXIF stamp (\(sampleStamp))")

        // 7. HDR Highlight Recovery (monotonicity & detail preservation above 1.0)
        do {
            let engine = try RenderEngine()
            let w = 64, h = 64
            let hdrDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
            hdrDesc.usage = [.shaderRead]
            let hdrTex = engine.device.makeTexture(descriptor: hdrDesc)!
            var rawPixels = [UInt16](repeating: 0, count: w * h * 4)
            let ridgeVal = Float16(2.6).bitPattern
            let grooveVal = Float16(1.4).bitPattern
            let oneVal = Float16(1.0).bitPattern
            for y in 0..<h {
                for x in 0..<w {
                    let idx = (y * w + x) * 4
                    let v = x < w / 2 ? ridgeVal : grooveVal
                    rawPixels[idx] = v
                    rawPixels[idx + 1] = v
                    rawPixels[idx + 2] = v
                    rawPixels[idx + 3] = oneVal
                }
            }
            hdrTex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: rawPixels, bytesPerRow: w * 8)

            var hdrParams = EditParameters()
            hdrParams.highlights = -1.0
            let outHDR = try engine.render(source: hdrTex, params: hdrParams, lut: nil)
            var outPixels = [UInt16](repeating: 0, count: w * h * 4)
            outHDR.getBytes(&outPixels, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

            let ridgeIdx = (32 * w + 16) * 4
            let grooveIdx = (32 * w + 48) * 4
            let ridgeOut = Float(Float16(bitPattern: outPixels[ridgeIdx]))
            let grooveOut = Float(Float16(bitPattern: outPixels[grooveIdx]))
            try check(ridgeOut < 0.98 && grooveOut < 0.98, "HDR highlights recovered below clipping (ridge=\(ridgeOut), groove=\(grooveOut))")
            try check(ridgeOut > grooveOut + 0.02, "HDR highlight detail separated monotonically (ridge=\(ridgeOut) > groove=\(grooveOut))")
            print("[PASS] 7. HDR Highlight Recovery (ridge=\(String(format: "%.3f", ridgeOut)) > groove=\(String(format: "%.3f", grooveOut)))")
        }

        // 8. GPU Color Pipeline (Shadows, Temp/Tint, Contrast, Split Toning)
        do {
            let engine = try RenderEngine()
            let w = 64, h = 64
            func makeSolidTex(_ r: Float, _ g: Float, _ b: Float) -> MTLTexture {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: w, height: h, mipmapped: false)
                desc.usage = [.shaderRead]
                let tex = engine.device.makeTexture(descriptor: desc)!
                var px = [UInt16](repeating: 0, count: w * h * 4)
                let rh = Float16(r).bitPattern, gh = Float16(g).bitPattern, bh = Float16(b).bitPattern, ah = Float16(1.0).bitPattern
                for i in stride(from: 0, to: px.count, by: 4) {
                    px[i] = rh; px[i + 1] = gh; px[i + 2] = bh; px[i + 3] = ah
                }
                tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 8)
                return tex
            }
            func sampleCenter(_ tex: MTLTexture) throws -> (Float, Float, Float) {
                var px = [UInt16](repeating: 0, count: w * h * 4)
                tex.getBytes(&px, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                let idx = (32 * w + 32) * 4
                return (Float(Float16(bitPattern: px[idx])), Float(Float16(bitPattern: px[idx + 1])), Float(Float16(bitPattern: px[idx + 2])))
            }

            // 8a. Shadows lift deep shadow without washing out midtones
            let shTex = makeSolidTex(0.015, 0.015, 0.015)
            let midTex = makeSolidTex(0.26, 0.26, 0.26)
            var shParams = EditParameters()
            shParams.shadows = 1.0
            let shBase = try sampleCenter(try engine.render(source: shTex, params: EditParameters(), lut: nil)).0
            let shLifted = try sampleCenter(try engine.render(source: shTex, params: shParams, lut: nil)).0
            let midBase = try sampleCenter(try engine.render(source: midTex, params: EditParameters(), lut: nil)).0
            let midWithSh = try sampleCenter(try engine.render(source: midTex, params: shParams, lut: nil)).0
            try check(shLifted > shBase + 0.10, "Shadows +1.0 strongly lifts deep shadow (\(shBase) -> \(shLifted))")
            try check(abs(midWithSh - midBase) < 0.03, "Shadows +1.0 preserves midtone (\(midBase) vs \(midWithSh))")

            // 8b. Temp/Tint preserves neutral luminance
            let grayTex = makeSolidTex(0.18, 0.18, 0.18)
            var tintParams = EditParameters()
            tintParams.colorBalanceMode = .tempTint
            tintParams.tint = 1.0
            let grayBase = try sampleCenter(try engine.render(source: grayTex, params: EditParameters(), lut: nil))
            let grayTint = try sampleCenter(try engine.render(source: grayTex, params: tintParams, lut: nil))
            let lumaBase = 0.2126 * grayBase.0 + 0.7152 * grayBase.1 + 0.0722 * grayBase.2
            let lumaTint = 0.2126 * grayTint.0 + 0.7152 * grayTint.1 + 0.0722 * grayTint.2
            try check(abs(lumaTint - lumaBase) < 0.03, "Temp/Tint preserves luminance (\(lumaBase) vs \(lumaTint))")

            // 8c. Contrast anchors 0.18 middle gray, deepens shadows, avoids highlight clipping
            let darkTex = makeSolidTex(0.05, 0.05, 0.05)
            let brightTex = makeSolidTex(0.36, 0.36, 0.36)
            var cParams = EditParameters()
            cParams.contrast = 1.0
            let gC = try sampleCenter(try engine.render(source: grayTex, params: cParams, lut: nil)).0
            let dBase = try sampleCenter(try engine.render(source: darkTex, params: EditParameters(), lut: nil)).0
            let dC = try sampleCenter(try engine.render(source: darkTex, params: cParams, lut: nil)).0
            let bBase = try sampleCenter(try engine.render(source: brightTex, params: EditParameters(), lut: nil)).0
            let bC = try sampleCenter(try engine.render(source: brightTex, params: cParams, lut: nil)).0
            try check(abs(gC - lumaBase) < 0.02, "Contrast anchors 0.18 gray (\(lumaBase) vs \(gC))")
            try check(dC < dBase - 0.03 && bC > bBase + 0.03 && bC < 0.90, "Contrast deepens shadows & lifts brights without clipping (dark \(dBase)->\(dC), bright \(bBase)->\(bC))")

            // 8d. Split Toning guards pure black & pure white
            let blackTex = makeSolidTex(0.0, 0.0, 0.0)
            let whiteTex = makeSolidTex(1.0, 1.0, 1.0)
            var stParams = EditParameters()
            stParams.splitToning = SplitToning(shadowHue: 0.58, shadowSaturation: 1.0, highlightHue: 0.10, highlightSaturation: 1.0, balance: 0.0)
            let blk = try sampleCenter(try engine.render(source: blackTex, params: stParams, lut: nil))
            let wht = try sampleCenter(try engine.render(source: whiteTex, params: stParams, lut: nil))
            try check(max(blk.0, max(blk.1, blk.2)) < 0.01, "Split Toning keeps pure black clean (\(blk))")
            try check(min(wht.0, min(wht.1, wht.2)) > 0.90, "Split Toning keeps pure white clean (\(wht))")

            // 8e. Film Fade lifts pure black smoothly while leaving bright tones untouched
            var fadeParams = EditParameters()
            fadeParams.fade = 1.0
            let blkFade = try sampleCenter(try engine.render(source: blackTex, params: fadeParams, lut: nil)).0
            let brBase = try sampleCenter(try engine.render(source: brightTex, params: EditParameters(), lut: nil)).0
            let brFade = try sampleCenter(try engine.render(source: brightTex, params: fadeParams, lut: nil)).0
            try check(blkFade > 0.10 && blkFade < 0.18, "Film Fade 1.0 lifts pure black to ~0.14 (\(blkFade))")
            try check(abs(brFade - brBase) < 0.01, "Film Fade leaves bright tones untouched (\(brBase) vs \(brFade))")

            // 8f. Lens Vignette keeps center bright and darkens corner
            var vigParams = EditParameters()
            vigParams.vignette = 1.0
            let vigTex = try engine.render(source: grayTex, params: vigParams, lut: nil)
            let vigCenter = try sampleCenter(vigTex).0
            var vigPx = [UInt16](repeating: 0, count: w * h * 4)
            vigTex.getBytes(&vigPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let cornerIdx = (2 * w + 2) * 4
            let vigCorner = Float(Float16(bitPattern: vigPx[cornerIdx]))
            try check(abs(vigCenter - lumaBase) < 0.02, "Vignette preserves center (\(lumaBase) vs \(vigCenter))")
            try check(vigCorner < vigCenter - 0.12, "Vignette darkens corner (\(vigCorner) < \(vigCenter))")

            // 8g. Clarity + De-sharpen + Black Mist render cleanly without NaN, halo, or ghosting
            var optParams = EditParameters()
            optParams.clarity = 0.6
            optParams.sharpness = -0.5
            optParams.mist = 0.4
            let optCenter = try sampleCenter(try engine.render(source: grayTex, params: optParams, lut: nil))
            try check(!optCenter.0.isNaN && !optCenter.1.isNaN && !optCenter.2.isNaN, "Clarity/Sharpness/Mist clean render")

            // Step-edge synthetic texture (128x128: left 0.04, right 0.35)
            let edgeSize = 128
            let edgeDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: edgeSize, height: edgeSize, mipmapped: false)
            edgeDesc.usage = [.shaderRead]
            edgeDesc.storageMode = .shared
            let edgeTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: edgeDesc))
            var edgeBytes = [UInt16](repeating: 0, count: edgeSize * edgeSize * 4)
            let leftF16 = Float16(0.04).bitPattern
            let rightF16 = Float16(0.35).bitPattern
            let oneF16 = Float16(1.0).bitPattern
            for y in 0..<edgeSize {
                for x in 0..<edgeSize {
                    let val = x < (edgeSize / 2) ? leftF16 : rightF16
                    let i = (y * edgeSize + x) * 4
                    edgeBytes[i] = val
                    edgeBytes[i + 1] = val
                    edgeBytes[i + 2] = val
                    edgeBytes[i + 3] = oneF16
                }
            }
            edgeBytes.withUnsafeBytes { ptr in
                edgeTex.replace(region: MTLRegionMake2D(0, 0, edgeSize, edgeSize), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: edgeSize * 8)
            }

            func readRowLuma(_ tex: MTLTexture, y: Int) -> [Float] {
                var px = [UInt16](repeating: 0, count: edgeSize * 4)
                tex.getBytes(&px, bytesPerRow: edgeSize * 8, from: MTLRegionMake2D(0, y, edgeSize, 1), mipmapLevel: 0)
                return (0..<edgeSize).map { Float(Float16(bitPattern: px[$0 * 4])) }
            }

            for clarVal: Float in [1.0, -1.0] {
                var p = EditParameters()
                p.clarity = clarVal
                let out = try engine.render(source: edgeTex, params: p, lut: nil)
                let row = readRowLuma(out, y: edgeSize / 2)
                let farDark = row[16]
                let nearDark = row[60]
                let nearBright = row[68]
                let farBright = row[112]
                try check(abs(nearDark - farDark) < 0.035 && abs(nearBright - farBright) < 0.035,
                          "Clarity \(clarVal) must not create strong-edge halo (dark \(farDark) vs \(nearDark), bright \(farBright) vs \(nearBright))")
            }

            var desharpParams = EditParameters()
            desharpParams.sharpness = -1.0
            let desharpOut = try engine.render(source: edgeTex, params: desharpParams, lut: nil)
            let desharpRow = readRowLuma(desharpOut, y: edgeSize / 2)
            for x in 58..<70 {
                try check(desharpRow[x] <= desharpRow[x + 1] + 1e-4,
                          "De-sharpen -1.0 must be monotonic across step edge without ghosting at x=\(x)")
            }

            // High-res (4096x32, resScale = 2.0) step-edge test to verify zero multi-res grid/ghosting
            let hiW = 4096, hiH = 32
            let hiDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: hiW, height: hiH, mipmapped: false)
            hiDesc.usage = [.shaderRead]
            hiDesc.storageMode = .shared
            let hiEdgeTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: hiDesc))
            var hiBytes = [UInt16](repeating: 0, count: hiW * hiH * 4)
            for y in 0..<hiH {
                for x in 0..<hiW {
                    let val = x < (hiW / 2) ? leftF16 : rightF16
                    let i = (y * hiW + x) * 4
                    hiBytes[i] = val; hiBytes[i + 1] = val; hiBytes[i + 2] = val; hiBytes[i + 3] = oneF16
                }
            }
            hiBytes.withUnsafeBytes { ptr in
                hiEdgeTex.replace(region: MTLRegionMake2D(0, 0, hiW, hiH), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: hiW * 8)
            }
            let hiDesharpOut = try engine.render(source: hiEdgeTex, params: desharpParams, lut: nil)
            var hiRowPx = [UInt16](repeating: 0, count: hiW * 4)
            hiDesharpOut.getBytes(&hiRowPx, bytesPerRow: hiW * 8, from: MTLRegionMake2D(0, hiH / 2, hiW, 1), mipmapLevel: 0)
            let hiRow = (0..<hiW).map { Float(Float16(bitPattern: hiRowPx[$0 * 4])) }
            for x in (hiW / 2 - 20)..<(hiW / 2 + 20) {
                try check(hiRow[x] <= hiRow[x + 1] + 1e-4,
                          "High-res 4096px De-sharpen -1.0 must be strictly monotonic without grid ghosting at x=\(x)")
            }

            // Mid-frequency stripe texture (6px bars: 0.14 vs 0.24 linear) verifying both +1.0 and -1.0 Clarity work
            let stripeTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: edgeDesc))
            var stripeBytes = [UInt16](repeating: 0, count: edgeSize * edgeSize * 4)
            let loBar = Float16(0.14).bitPattern
            let hiBar = Float16(0.24).bitPattern
            for y in 0..<edgeSize {
                for x in 0..<edgeSize {
                    let val = ((x / 6) % 2 == 0) ? loBar : hiBar
                    let i = (y * edgeSize + x) * 4
                    stripeBytes[i] = val
                    stripeBytes[i + 1] = val
                    stripeBytes[i + 2] = val
                    stripeBytes[i + 3] = oneF16
                }
            }
            stripeBytes.withUnsafeBytes { ptr in
                stripeTex.replace(region: MTLRegionMake2D(0, 0, edgeSize, edgeSize), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: edgeSize * 8)
            }
            func stripeContrast(_ tex: MTLTexture) -> Float {
                let row = readRowLuma(tex, y: edgeSize / 2)
                let slice = row[24..<104]
                return (slice.max() ?? 0) - (slice.min() ?? 0)
            }
            let baseStripeC = stripeContrast(try engine.render(source: stripeTex, params: EditParameters(), lut: nil))
            var clarPosParams = EditParameters(); clarPosParams.clarity = 1.0
            var clarNegParams = EditParameters(); clarNegParams.clarity = -1.0
            let posStripeC = stripeContrast(try engine.render(source: stripeTex, params: clarPosParams, lut: nil))
            let negStripeC = stripeContrast(try engine.render(source: stripeTex, params: clarNegParams, lut: nil))
            try check(posStripeC > baseStripeC * 1.25, "Clarity +1.0 boosts mid-frequency contrast (\(baseStripeC) -> \(posStripeC))")
            try check(negStripeC < baseStripeC * 0.65, "Clarity -1.0 meaningfully softens mid-frequency contrast (\(baseStripeC) -> \(negStripeC))")

            // 8i. Shadows +1.0 & Highlights -1.0 must not introduce 5px sparse-tap edge halos
            for (label, mod): (String, (inout EditParameters) -> Void) in [
                ("Shadows +1.0", { $0.shadows = 1.0 }),
                ("Highlights -1.0", { $0.highlights = -1.0 })
            ] {
                var p = EditParameters()
                mod(&p)
                let out = try engine.render(source: edgeTex, params: p, lut: nil)
                let row = readRowLuma(out, y: edgeSize / 2)
                try check(abs(row[60] - row[16]) < 0.01 && abs(row[68] - row[112]) < 0.01,
                          "\(label) must not create edge halo (dark \(row[16]) vs \(row[60]), bright \(row[112]) vs \(row[68]))")
            }

            // 8j. Clean Original RAW whites (<=0.92 untouched) & hue-preserving HDR shoulder
            let nearWhiteOut = try sampleCenter(try engine.render(source: makeSolidTex(0.90, 0.90, 0.90), params: EditParameters(), lut: nil)).0
            try check(nearWhiteOut > 0.945, "Original RAW 0.90 linear stays crisp without dulling (\(nearWhiteOut))")
            let hdrRedOut = try sampleCenter(try engine.render(source: makeSolidTex(1.50, 0.30, 0.10), params: EditParameters(), lut: nil))
            func srgbToLin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            let linRatioGR = srgbToLin(hdrRedOut.1) / max(srgbToLin(hdrRedOut.0), 1e-5)
            try check(abs(linRatioGR - 0.20) < 0.025, "HDR shoulder preserves hue ratio G/R (~0.20, got \(linRatioGR))")

            // 8k. Diagonal-normalized Vignette consistency between 1:1 and 3:2 aspect ratios
            func vignetteCornerRatio(width vw: Int, height vh: Int) throws -> Float {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: vw, height: vh, mipmapped: false)
                d.usage = [.shaderRead]
                let t = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: d))
                var px = [UInt16](repeating: 0, count: vw * vh * 4)
                let g16 = Float16(0.18).bitPattern
                for i in stride(from: 0, to: px.count, by: 4) {
                    px[i] = g16; px[i + 1] = g16; px[i + 2] = g16; px[i + 3] = oneF16
                }
                t.replace(region: MTLRegionMake2D(0, 0, vw, vh), mipmapLevel: 0, withBytes: px, bytesPerRow: vw * 8)
                let out = try engine.render(source: t, params: vigParams, lut: nil)
                var outPx = [UInt16](repeating: 0, count: vw * vh * 4)
                out.getBytes(&outPx, bytesPerRow: vw * 8, from: MTLRegionMake2D(0, 0, vw, vh), mipmapLevel: 0)
                let cVal = Float(Float16(bitPattern: outPx[((vh / 2) * vw + (vw / 2)) * 4]))
                let kVal = Float(Float16(bitPattern: outPx[0]))
                return kVal / max(cVal, 1e-4)
            }
            let vigRatio1x1 = try vignetteCornerRatio(width: 128, height: 128)
            let vigRatio3x2 = try vignetteCornerRatio(width: 192, height: 128)
            try check(abs(vigRatio1x1 - vigRatio3x2) < 0.03,
                      "Vignette corner falloff consistent across 1:1 (\(vigRatio1x1)) and 3:2 (\(vigRatio3x2))")

            // 8l. Luminance-unified Film Fade avoids shadow color cast
            let darkRedFade = try sampleCenter(try engine.render(source: makeSolidTex(0.08, 0.005, 0.005), params: fadeParams, lut: nil))
            try check(darkRedFade.0 > darkRedFade.1 + 0.10 && abs(darkRedFade.1 - darkRedFade.2) < 1e-3,
                      "Film Fade preserves dark red hue without cyan cast (\(darkRedFade))")

            // 8m. Positive Sharpness suppresses flat-wall micro-noise while boosting real edges
            let flatNoiseTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: edgeDesc))
            var noiseBytes = [UInt16](repeating: 0, count: edgeSize * edgeSize * 4)
            let nLo = Float16(0.180).bitPattern
            let nHi = Float16(0.181).bitPattern
            for y in 0..<edgeSize {
                for x in 0..<edgeSize {
                    let v = ((x + y) % 2 == 0) ? nLo : nHi
                    let i = (y * edgeSize + x) * 4
                    noiseBytes[i] = v; noiseBytes[i + 1] = v; noiseBytes[i + 2] = v; noiseBytes[i + 3] = oneF16
                }
            }
            noiseBytes.withUnsafeBytes { ptr in
                flatNoiseTex.replace(region: MTLRegionMake2D(0, 0, edgeSize, edgeSize), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: edgeSize * 8)
            }
            var sharpPosParams = EditParameters(); sharpPosParams.sharpness = 1.0
            let flatBaseC = stripeContrast(try engine.render(source: flatNoiseTex, params: EditParameters(), lut: nil))
            let flatSharpC = stripeContrast(try engine.render(source: flatNoiseTex, params: sharpPosParams, lut: nil))
            try check(abs(flatSharpC - flatBaseC) < 0.003,
                      "Positive Sharpness +1.0 suppresses flat-wall micro-noise (\(flatBaseC) -> \(flatSharpC))")
            let edgeSharpC = stripeContrast(try engine.render(source: stripeTex, params: sharpPosParams, lut: nil))
            try check(edgeSharpC > baseStripeC * 1.05,
                      "Positive Sharpness +1.0 boosts real edge contrast (\(baseStripeC) -> \(edgeSharpC))")

            // 8n. Film LUT default strength is 75% and B&W stocks lock to 100% pure monochrome
            try check(abs(EditParameters().filmLUT.intensity - 0.75) < 1e-4, "Default film LUT intensity is 75%")
            var bwLowInt = EditParameters()
            bwLowInt.filmLUT.selectedPresetID = "ilfordHP5"
            bwLowInt.filmLUT.intensity = 0.40
            let bwLUT = catalog.loadLUT(for: "ilfordHP5")
            let bwOut = try sampleCenter(try engine.render(source: makeSolidTex(0.50, 0.10, 0.05), params: bwLowInt, lut: bwLUT))
            try check(abs(bwOut.0 - bwOut.1) < 0.002 && abs(bwOut.1 - bwOut.2) < 0.002,
                      "B&W stock renders 100% pure monochrome regardless of intensity (\(bwOut))")

            // 8o. Async preview pool + GPU histogram parity with CPU computeHistogram
            let cpuOut = try engine.render(source: edgeTex, params: EditParameters(), lut: nil)
            let cpuHist = engine.computeHistogram(from: cpuOut)
            final class AsyncBox: @unchecked Sendable {
                var value: Result<(MTLTexture, HistogramData), Error>?
            }
            for iter in 0..<5 {
                let sem = DispatchSemaphore(value: 0)
                let box = AsyncBox()
                engine.renderPreviewAsync(source: edgeTex, params: EditParameters(), lut: nil) { res in
                    box.value = res
                    sem.signal()
                }
                try check(sem.wait(timeout: .now() + 5.0) == .success, "renderPreviewAsync completed within timeout (iter \(iter))")
                let (tex, gpuHist) = try XCTUnwrapCompat(box.value).get()
                try check(tex.width == edgeSize && tex.height == edgeSize, "renderPreviewAsync output dimensions match")
                try check(gpuHist.luma.count == 64 && (gpuHist.luma.max() ?? 0) > 0.99, "GPU histogram normalized cleanly")
                try check(gpuHist.shadowClipped == cpuHist.shadowClipped && gpuHist.highlightClipped == cpuHist.highlightClipped,
                          "GPU histogram clipping flags match CPU")
                let cpuPeakBin = cpuHist.luma.enumerated().max(by: { $0.element < $1.element })?.offset ?? -1
                let gpuPeakBin = gpuHist.luma.enumerated().max(by: { $0.element < $1.element })?.offset ?? -2
                try check(abs(cpuPeakBin - gpuPeakBin) <= 1, "GPU histogram peak bin (\(gpuPeakBin)) matches CPU (\(cpuPeakBin))")
            }

            // 8p. Physical LightLeakEngine stress test:
            //     zero NaN, strictly additive, source diversity, continuous spectra,
            //     core-vs-edge color progression, grain preservation in leaked region, roll-level consistency
            var seenKinds = Set<LightLeakSourceKind>()
            var distinctGreenWeights = Set<Int>()
            for s in 1...80 {
                let leak = LightLeakEngine.generate(seed: UInt32(s * 104729 + 17), probability: 1.0)
                try check(leak.isActive && !leak.sources.isEmpty, "LightLeakEngine probability 1.0 always emits")
                if let pk = leak.primaryKind { seenKinds.insert(pk) }
                for src in leak.sources {
                    seenKinds.insert(src.kind)
                    distinctGreenWeights.insert(Int((src.transmission.y * 100.0).rounded()))
                }
                if s <= 30 {
                    let testRecipe = BlindDevelopRecipe.leakOnly(
                        editionNumber: s,
                        seed: UInt32(s * 104729 + 17),
                        lightLeak: leak
                    )
                    let out = try engine.render(source: grayTex, params: EditParameters(), lut: nil, blindRecipe: testRecipe)
                    var px = [UInt16](repeating: 0, count: w * h * 4)
                    out.getBytes(&px, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                    var peakChannelDelta: Float = 0
                    for i in stride(from: 0, to: px.count, by: 4) {
                        let r = Float(Float16(bitPattern: px[i]))
                        let g = Float(Float16(bitPattern: px[i + 1]))
                        let b = Float(Float16(bitPattern: px[i + 2]))
                        try check(!r.isNaN && !g.isNaN && !b.isNaN, "LightLeak seed \(s) must not produce NaN")
                        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                        try check(lum >= lumaBase - 0.02, "LightLeak seed \(s) must be strictly additive (no black-bar NaN artifact: \(lum) < \(lumaBase))")
                        let dMax = max(r - grayBase.0, max(g - grayBase.1, b - grayBase.2))
                        if dMax > peakChannelDelta { peakChannelDelta = dMax }
                    }
                    try check(peakChannelDelta >= 0.14,
                              "LightLeak seed \(s) (\(leak.exifLabel ?? "-")) must be clearly visible in-frame (peakDelta=\(peakChannelDelta))")
                }
            }
            try check(seenKinds.count == 5, "LightLeakEngine free One-of-One mode covers all 5 physical source kinds (\(seenKinds.count)/5)")
            try check(distinctGreenWeights.count >= 12, "LightLeakEngine produces continuous non-fixed spectra (\(distinctGreenWeights.count) distinct G weights)")

            // Roll-end loading fog check on frame 0
            var sawLoadingFog = false
            let testRollID = UUID()
            for s in 1...40 {
                let rollCtx = LightLeakRollContext(rollID: testRollID, frameIndex: 0)
                let rLeak = LightLeakEngine.generate(seed: UInt32(s * 7919 + 3), probability: 0.0, roll: rollCtx)
                if rLeak.sources.contains(where: { $0.kind == .loadingFog }) {
                    sawLoadingFog = true
                    break
                }
            }
            try check(sawLoadingFog, "Roll frame 0 can produce roll-end loading fog")

            // Physics check: three-layer emulsion color progression (hot core more neutral than mid-density red/orange edge)
            // + film grain preservation inside leaked region
            let strongSource = LightLeakSourceGPU(
                p0: SIMD4<Float>(0.0, 0.0, 0.0, 1.0),
                p1: SIMD4<Float>(Float(LightLeakSourceKind.sealGap.rawValue), 12.0, 0.35, 1.0),
                p2: SIMD4<Float>(1.0, 0.20, 0.03, 1234.0),
                p3: SIMD4<Float>(2.5, 0.0, 0.6, 0.2),
                p4: .zero
            )
            let physicsLeak = LightLeakRecipe(
                sources: [strongSource],
                dwell: SIMD3<Float>(0, 1, 0),
                transportSign: 1,
                stripPosition: 0,
                smearLength: 0,
                smearDecay: 0,
                blurScale: 1.0,
                psfWeights: SIMD4<Float>(0.35, 0.30, 0.20, 0.15),
                occluder: SIMD4<Float>(0, 0, 0.01, 1),
                occluderNoise: .zero,
                seed: 4242
            )
            let physicsRecipe = BlindDevelopRecipe.leakOnly(editionNumber: 99, seed: 4242, lightLeak: physicsLeak)
            let physOut = try engine.render(source: grayTex, params: EditParameters(), lut: nil, blindRecipe: physicsRecipe)
            var physPx = [UInt16](repeating: 0, count: w * h * 4)
            physOut.getBytes(&physPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            var coreGOverR: [Float] = []
            var edgeGOverR: [Float] = []
            for i in stride(from: 0, to: physPx.count, by: 4) {
                let r = Float(Float16(bitPattern: physPx[i]))
                let g = Float(Float16(bitPattern: physPx[i + 1]))
                let b = Float(Float16(bitPattern: physPx[i + 2]))
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                if lum > 0.85 && r > 0.90 {
                    coreGOverR.append(g / max(r, 1e-4))
                } else if lum > lumaBase + 0.08 && lum < 0.70 && r > b + 0.10 {
                    edgeGOverR.append(g / max(r, 1e-4))
                }
            }
            if !coreGOverR.isEmpty && !edgeGOverR.isEmpty {
                let coreMean = coreGOverR.reduce(0, +) / Float(coreGOverR.count)
                let edgeMean = edgeGOverR.reduce(0, +) / Float(edgeGOverR.count)
                try check(coreMean > edgeMean, "Leak hot core G/R (\(coreMean)) must shift more neutral/yellow-white than red edge (\(edgeMean))")
            }

            // Grain preservation inside leaked region (pre-grain injection)
            var leakGrainParams = EditParameters()
            leakGrainParams.grain = GrainProfile.medium400.defaultSettings
            let leakGrainOut = try engine.render(source: grayTex, params: leakGrainParams, lut: nil, blindRecipe: physicsRecipe)
            var lgPx = [UInt16](repeating: 0, count: w * h * 4)
            leakGrainOut.getBytes(&lgPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            var leakDiffSq: Double = 0
            var leakDiffN = 0
            var minPhysLum: Float = 999
            var maxPhysLum: Float = -999
            for i in stride(from: 0, to: lgPx.count, by: 4) {
                let r0 = Float(Float16(bitPattern: physPx[i]))
                let g0 = Float(Float16(bitPattern: physPx[i + 1]))
                let b0 = Float(Float16(bitPattern: physPx[i + 2]))
                let lum0 = 0.2126 * r0 + 0.7152 * g0 + 0.0722 * b0
                if lum0 < minPhysLum { minPhysLum = lum0 }
                if lum0 > maxPhysLum { maxPhysLum = lum0 }
                if lum0 > lumaBase + 0.10 && lum0 < 0.80 {
                    let r1 = Float(Float16(bitPattern: lgPx[i]))
                    let g1 = Float(Float16(bitPattern: lgPx[i + 1]))
                    let b1 = Float(Float16(bitPattern: lgPx[i + 2]))
                    let d = Double(0.2126 * (r1 - r0) + 0.7152 * (g1 - g0) + 0.0722 * (b1 - b0))
                    leakDiffSq += d * d
                    leakDiffN += 1
                }
            }
            try check(
                leakDiffN > 20,
                "Mid-density leak region has enough samples (\(leakDiffN), lumaBase=\(lumaBase), physLum=[\(minPhysLum)..\(maxPhysLum)], device=\(engine.device.name), leakMaxTG=\(engine.lightLeakRenderPipeline.maxTotalThreadsPerThreadgroup))"
            )
            let leakGrainStd = sqrt(leakDiffSq / Double(max(1, leakDiffN)))
            try check(leakGrainStd > 0.005, "Film grain must be preserved inside leaked regions (std=\(leakGrainStd))")

            // 8h. Film Grain: zero-bias mean, perceptible stdDev, and B&W monochrome neutrality
            var grainParams = EditParameters()
            grainParams.grain = GrainProfile.medium400.defaultSettings
            let grainTex = try engine.render(source: grayTex, params: grainParams, lut: nil)
            var grainPx = [UInt16](repeating: 0, count: w * h * 4)
            grainTex.getBytes(&grainPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            var sumR: Float = 0
            for i in stride(from: 0, to: grainPx.count, by: 4) {
                let r = Float(Float16(bitPattern: grainPx[i]))
                try check(!r.isNaN, "Grain pixel must not be NaN")
                sumR += r
            }
            let meanR = sumR / Float(w * h)
            var varR: Float = 0
            for i in stride(from: 0, to: grainPx.count, by: 4) {
                let d = Float(Float16(bitPattern: grainPx[i])) - meanR
                varR += d * d
            }
            let stdR = sqrt(varR / Float(w * h))
            try check(abs(meanR - lumaBase) < 0.02, "Grain preserves mean luminance (\(lumaBase) vs \(meanR))")
            try check(stdR > 0.015 && stdR < 0.08, "Grain stdDev is perceptible and controlled (std=\(stdR))")

            var monoGrainParams = EditParameters()
            monoGrainParams.grain = GrainProfile.silverMono.defaultSettings
            let monoSample = try sampleCenter(try engine.render(source: grayTex, params: monoGrainParams, lut: nil))
            try check(abs(monoSample.0 - monoSample.1) < 1e-4 && abs(monoSample.1 - monoSample.2) < 1e-4, "Silver Mono grain preserves R=G=B neutrality (\(monoSample))")

            // 8i. B&W Film LUT + Split Toning preserves toning tint (Split Toning runs post-LUT)
            let bwStockLUT = CuratedFilmCatalog().loadLUT(for: "ilfordHP5")
            var bwToneParams = EditParameters()
            bwToneParams.filmLUT.selectedPresetID = "ilfordHP5"
            bwToneParams.splitToning = SplitToning(shadowHue: 0.58, shadowSaturation: 0.85, highlightHue: 0.10, highlightSaturation: 0.85, balance: 0.0)
            let bwToned = try sampleCenter(try engine.render(source: darkTex, params: bwToneParams, lut: bwStockLUT))
            try check(abs(bwToned.0 - bwToned.2) > 0.02, "B&W film stock + Split Toning applies visible split tone (\(bwToned))")

            // 8q. Light-leak inverse-shoulder responds on bright highlights (>0.80 linear) & single-RAW frameCount=1 skips loadingFog
            let hiSkyTex = makeSolidTex(0.85, 0.85, 0.85)
            let hiSkyBase = try sampleCenter(try engine.render(source: hiSkyTex, params: EditParameters(), lut: nil))
            let modLeakSource = LightLeakSourceGPU(
                p0: SIMD4<Float>(0.5, -0.02, 0.5, 1.02),
                p1: SIMD4<Float>(Float(LightLeakSourceKind.sealGap.rawValue), 0.55, 0.65, 1.2),
                p2: SIMD4<Float>(1.0, 0.18, 0.02, 777.0),
                p3: SIMD4<Float>(2.0, 0.0, 0.5, 0.0),
                p4: .zero
            )
            let modLeak = LightLeakRecipe(
                sources: [modLeakSource],
                dwell: SIMD3<Float>(0, 1, 0),
                transportSign: 1,
                stripPosition: 0,
                smearLength: 0,
                smearDecay: 0,
                blurScale: 1.0,
                psfWeights: SIMD4<Float>(0.25, 0.25, 0.25, 0.25),
                occluder: SIMD4<Float>(0, 0, 0.01, 1),
                occluderNoise: .zero,
                seed: 777
            )
            let hiSkyLeaked = try sampleCenter(try engine.render(
                source: hiSkyTex,
                params: EditParameters(),
                lut: nil,
                blindRecipe: BlindDevelopRecipe.leakOnly(editionNumber: 1, seed: 777, lightLeak: modLeak)
            ))
            try check(hiSkyLeaked.0 > hiSkyBase.0 + 0.008 && hiSkyLeaked.0 > hiSkyLeaked.2 + 0.005,
                      "Moderate light leak warms bright 0.85 linear highlight without dead zone (base=\(hiSkyBase) -> leaked=\(hiSkyLeaked))")

            for s in 1...50 {
                let singleFileCtx = LightLeakRollContext(rollID: testRollID, frameIndex: 0, frameCount: 1)
                let singleLeak = LightLeakEngine.generate(seed: UInt32(s * 6151 + 9), probability: 0.0, roll: singleFileCtx)
                try check(!singleLeak.isActive, "Single-RAW open (frameCount=1) must never trigger roll-leader loadingFog")
            }

            // 8r. Post-optics Film Grain stays crisp even under negative sharpness (-1.0) & negative clarity (-1.0)
            var softOpticsGrainParams = EditParameters()
            softOpticsGrainParams.sharpness = -1.0
            softOpticsGrainParams.clarity = -1.0
            softOpticsGrainParams.grain = GrainProfile.medium400.defaultSettings
            let softGrainTex = try engine.render(source: grayTex, params: softOpticsGrainParams, lut: nil)
            var softGrainPx = [UInt16](repeating: 0, count: w * h * 4)
            softGrainTex.getBytes(&softGrainPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            var sgMean: Float = 0
            for i in stride(from: 0, to: softGrainPx.count, by: 4) {
                sgMean += Float(Float16(bitPattern: softGrainPx[i]))
            }
            sgMean /= Float(w * h)
            var sgVar: Float = 0
            for i in stride(from: 0, to: softGrainPx.count, by: 4) {
                let d = Float(Float16(bitPattern: softGrainPx[i])) - sgMean
                sgVar += d * d
            }
            let sgStd = sqrt(sgVar / Float(w * h))
            try check(sgStd > 0.014, "Film grain runs after soft-lens de-sharpen & negative clarity so grain remains crisp (std=\(sgStd))")

            // 8s. High-res thin 2px specular line preserves Halation across >4x downsample + generates mipmaps when requested
            let specW = 2048, specH = 128
            let specDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: specW, height: specH, mipmapped: false)
            specDesc.usage = [.shaderRead]
            let specTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: specDesc))
            var specBytes = [UInt16](repeating: 0, count: specW * specH * 4)
            let darkBg16 = Float16(0.02).bitPattern
            let brightWire16 = Float16(1.20).bitPattern
            // x = 1020..1021 sits deliberately between 512px single-tap centers (which fall at x = 2, 6, 10, ..., 1018, 1022)
            for y in 0..<specH {
                for x in 0..<specW {
                    let v = (x == 1020 || x == 1021) ? brightWire16 : darkBg16
                    let i = (y * specW + x) * 4
                    specBytes[i] = v; specBytes[i + 1] = v; specBytes[i + 2] = v; specBytes[i + 3] = oneF16
                }
            }
            specBytes.withUnsafeBytes { ptr in
                specTex.replace(region: MTLRegionMake2D(0, 0, specW, specH), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: specW * 8)
            }
            var thinHaloParams = EditParameters()
            thinHaloParams.halation = HalationSettings(mode: .halation, intensity: 0.90, threshold: 0.75, radius: 1.5)
            let thinHaloOut = try engine.render(source: specTex, params: thinHaloParams, lut: nil, generateMipmaps: true)
            try check(thinHaloOut.mipmapLevelCount > 5, "generateMipmaps: true builds full mipmap chain (\(thinHaloOut.mipmapLevelCount) levels)")
            var haloRowPx = [UInt16](repeating: 0, count: specW * 4)
            thinHaloOut.getBytes(&haloRowPx, bytesPerRow: specW * 8, from: MTLRegionMake2D(0, specH / 2, specW, 1), mipmapLevel: 0)
            let haloNeighborR = Float(Float16(bitPattern: haloRowPx[1026 * 4]))
            let haloNeighborB = Float(Float16(bitPattern: haloRowPx[1026 * 4 + 2]))
            try check(haloNeighborR > haloNeighborB + 0.025,
                      "Area-prefiltered halation_extract captures off-grid 2px specular wire (\(haloNeighborR) vs \(haloNeighborB))")

            // 8t. Auto-inscribed straighten eliminates black corner triangles & false shadowClipped; equal-width top histogram bin; UUID LUT cache
            var straightParams = EditParameters()
            straightParams.geometry.straightenDegrees = 12.0
            let straightOut = try engine.render(source: grayTex, params: straightParams, lut: nil)
            var stPx = [UInt16](repeating: 0, count: w * h * 4)
            straightOut.getBytes(&stPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            for (cx, cy) in [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)] {
                let cVal = Float(Float16(bitPattern: stPx[(cy * w + cx) * 4]))
                try check(cVal > 0.35, "Straighten 12° corner (\(cx),\(cy)) must be auto-inscribed with zero black border (got \(cVal))")
            }
            let straightHist = engine.computeHistogram(from: straightOut)
            try check(!straightHist.shadowClipped, "Straighten 12° must not trigger false shadowClipped warning")

            let nearPeakWhite = try engine.render(source: makeSolidTex(2.2, 2.2, 2.2), params: EditParameters(), lut: nil)
            let peakHist = engine.computeHistogram(from: nearPeakWhite)
            try check(peakHist.luma[63] > 0.99, "Equal-width histogram places 0.996 sRGB highlights into top bin 63 (got \(peakHist.luma[63]))")

            let customA = LUT3D(title: "Custom LUT", size: 2, data: [
                SIMD4(0,0,0,1), SIMD4(1,0,0,1), SIMD4(0,1,0,1), SIMD4(1,1,0,1),
                SIMD4(0,0,1,1), SIMD4(1,0,1,1), SIMD4(0,1,1,1), SIMD4(1,1,1,1)
            ])
            let customB = LUT3D(title: "Custom LUT", size: 2, data: [
                SIMD4(0.2,0,0,1), SIMD4(1,0,0,1), SIMD4(0.2,0.5,0,1), SIMD4(1,0.5,0,1),
                SIMD4(0.2,0,0.5,1), SIMD4(1,0,0.5,1), SIMD4(0.2,0.5,0.5,1), SIMD4(1,0.5,0.5,1)
            ])
            var lutCacheParams = EditParameters()
            lutCacheParams.filmLUT.intensity = 1.0
            let outCustomA = try sampleCenter(try engine.render(source: grayTex, params: lutCacheParams, lut: customA))
            let outCustomB = try sampleCenter(try engine.render(source: grayTex, params: lutCacheParams, lut: customB))
            try check(abs(outCustomA.1 - outCustomB.1) > 0.05, "UUID-keyed LUT cache distinguishes untitled custom LUTs (\(outCustomA) vs \(outCustomB))")

            // 8u. B&W Blind-Develop keeps 100% pure monochrome neutrality across bright dust, fibers & scratches
            var bwBlindParams = EditParameters()
            bwBlindParams.filmLUT.selectedPresetID = "ilfordHP5"
            let bwBlindRecipe = BlindDevelopRecipe(
                editionNumber: 7,
                seed: 0x5150C0DE,
                dustCount: 20,
                dustScale: 1.4,
                dustOpacity: 0.85,
                dustBrightRatio: 1.0,
                fiberCount: 4,
                fiberLengthScale: 1.6,
                fiberOpacity: 0.80,
                unevenStyle: 1,
                unevenStrength: 0.12,
                unevenFreq: 2.2,
                unevenAngle: 0.7,
                scratchCount: 2,
                scratchIntensity: 0.36,
                scratchHorizontal: false
            )
            let bwBlindOut = try engine.render(source: grayTex, params: bwBlindParams, lut: bwStockLUT, blindRecipe: bwBlindRecipe)
            var bwBlindPx = [UInt16](repeating: 0, count: w * h * 4)
            bwBlindOut.getBytes(&bwBlindPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w * 1, h), mipmapLevel: 0)
            for i in stride(from: 0, to: bwBlindPx.count, by: 4) {
                let r = Float(Float16(bitPattern: bwBlindPx[i]))
                let g = Float(Float16(bitPattern: bwBlindPx[i + 1]))
                let b = Float(Float16(bitPattern: bwBlindPx[i + 2]))
                try check(abs(r - g) < 1e-3 && abs(g - b) < 1e-3,
                          "B&W blind develop must stay pure monochrome on bright dust/scratches (\(r), \(g), \(b))")
            }

            // 8v. Physical Film Scratches & Micro-Scratches: visibility, zero NaN/AABB-flood, force non-uniformity & B&W purity
            let scratchBaseOut = try engine.render(source: grayTex, params: EditParameters(), lut: nil)
            var scratchBasePx = [UInt16](repeating: 0, count: w * h * 4)
            scratchBaseOut.getBytes(&scratchBasePx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let baseLum0 = 0.2126 * Float(Float16(bitPattern: scratchBasePx[0]))
                         + 0.7152 * Float(Float16(bitPattern: scratchBasePx[1]))
                         + 0.0722 * Float(Float16(bitPattern: scratchBasePx[2]))

            var visibleScratchSeeds = 0
            var nonUniformSeeds = 0
            for sIdx in 0..<16 {
                let sSeed = UInt32(0x13572468 &+ UInt32(sIdx) &* 0x9E3779B9) | 1
                let sRecipe = BlindDevelopRecipe(
                    editionNumber: sIdx + 1,
                    seed: sSeed,
                    scratchCount: 2 + (sIdx % 2),
                    scratchIntensity: 0.72,
                    scratchHorizontal: (sIdx % 3 != 0)
                )
                let sOut = try engine.render(source: grayTex, params: EditParameters(), lut: nil, blindRecipe: sRecipe)
                var sPx = [UInt16](repeating: 0, count: w * h * 4)
                sOut.getBytes(&sPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)

                var touchedCount = 0
                var activeSum: Float = 0
                var activeCount = 0
                var peakDelta: Float = 0
                for p in stride(from: 0, to: sPx.count, by: 4) {
                    let r = Float(Float16(bitPattern: sPx[p]))
                    let g = Float(Float16(bitPattern: sPx[p + 1]))
                    let b = Float(Float16(bitPattern: sPx[p + 2]))
                    try check(r.isFinite && g.isFinite && b.isFinite, "Scratch pixel must be finite (seed=\(sSeed))")
                    let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    let d = abs(lum - baseLum0)
                    if d > 0.005 {
                        touchedCount += 1
                    }
                    if d > 0.015 {
                        activeSum += d
                        activeCount += 1
                    }
                    if d > peakDelta {
                        peakDelta = d
                    }
                }
                let touchedRatio = Float(touchedCount) / Float(w * h)
                try check(touchedRatio < 0.035,
                          "Scratch AABB must never flood bounding box (seed=\(sSeed), ratio=\(touchedRatio))")
                if peakDelta > 0.06 && touchedCount >= 8 {
                    visibleScratchSeeds += 1
                }
                if activeCount >= 6 {
                    let meanActive = activeSum / Float(activeCount)
                    if peakDelta > meanActive * 1.65 {
                        nonUniformSeeds += 1
                    }
                }

                if sIdx < 4 {
                    let bwOut = try engine.render(source: grayTex, params: bwBlindParams, lut: bwStockLUT, blindRecipe: sRecipe)
                    var bwPx = [UInt16](repeating: 0, count: w * h * 4)
                    bwOut.getBytes(&bwPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                    for p in stride(from: 0, to: bwPx.count, by: 16) {
                        let r = Float(Float16(bitPattern: bwPx[p]))
                        let g = Float(Float16(bitPattern: bwPx[p + 1]))
                        let b = Float(Float16(bitPattern: bwPx[p + 2]))
                        try check(abs(r - g) < 1e-3 && abs(g - b) < 1e-3,
                                  "B&W physical scratch must stay strictly monochrome (\(r), \(g), \(b))")
                    }
                }
            }
            try check(visibleScratchSeeds >= 14,
                      "At least 14/16 multi-scratch seeds must render perceptibly at preview scale (got \(visibleScratchSeeds)/16)")
            try check(nonUniformSeeds >= 13,
                      "Physical scratches must exhibit uneven pressure variation rather than flat uniform intensity (got \(nonUniformSeeds)/16)")

            print("[PASS] 8. GPU Color Pipeline (Shadows, Temp/Tint, Contrast, Split Toning, Fade, Vignette, Optics, Grain std=\(String(format: "%.3f", stdR)))")
        }

        // 9. RollStore Session Persistence & CatalogStore.removeRecords
        do {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("darkroom_roll_test_\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let rollsURL = tmpDir.appendingPathComponent("rolls.json")
            let catURL = tmpDir.appendingPathComponent("catalog.json")
            let folderA = tmpDir.appendingPathComponent("Trip_A", isDirectory: true)
            try FileManager.default.createDirectory(at: folderA, withIntermediateDirectories: true)

            let rStore = RollStore(storeURL: rollsURL)
            let roll = rStore.upsertRoll(folderURL: folderA)
            rStore.renameRoll(id: roll.id, title: "2026 川西")

            let reloaded = RollStore(storeURL: rollsURL)
            try check(reloaded.rolls.count == 1 && reloaded.rolls[0].title == "2026 川西", "RollStore persists & reloads roll")
            try check(reloaded.activeRollID == roll.id, "RollStore persists activeRollID")
            reloaded.removeRoll(id: roll.id)
            try check(reloaded.rolls.isEmpty && reloaded.activeRollID == nil, "RollStore removeRoll clears activeRollID")

            let cStore = CatalogStore(storeURL: catURL)
            let sampleFile = folderA.appendingPathComponent("DSC_0001.NEF")
            cStore.update(url: sampleFile, flag: .rejected, rating: 1)
            try check(cStore.record(for: sampleFile).flag == .rejected, "CatalogStore stores flag")
            cStore.removeRecords(for: [sampleFile])
            try check(cStore.record(for: sampleFile).flag == .unflagged, "CatalogStore.removeRecords prunes deleted file")
            print("[PASS] 9. RollStore Session Persistence & CatalogStore.removeRecords")
        }

        // 10. JPEGExporter Conflict Resolution & File Size Limit
        do {
            let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("darkroom_export_test_\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tmpDir) }

            let baseFile = tmpDir.appendingPathComponent("photo_darkroom.jpg")
            try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: baseFile)
            let overwriteURL = JPEGExporter.resolveDestinationURL(baseFile, policy: .overwrite)
            try check(overwriteURL == baseFile, "Overwrite keeps original URL")
            let suffixURL = JPEGExporter.resolveDestinationURL(baseFile, policy: .appendSuffix)
            try check(suffixURL.lastPathComponent == "photo_darkroom_1.jpg", "Append suffix produces _1: \(suffixURL.lastPathComponent)")

            // High-entropy noisy 512x512 CGImage to test size limit convergence
            let w = 512, h = 512
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            var rng: UInt64 = 0x123456789ABCDEF0
            for i in stride(from: 0, to: pixels.count, by: 4) {
                rng = rng &* 6364136223846793005 &+ 1
                pixels[i] = UInt8((rng >> 56) & 0xFF)
                pixels[i + 1] = UInt8((rng >> 48) & 0xFF)
                pixels[i + 2] = UInt8((rng >> 40) & 0xFF)
                pixels[i + 3] = 255
            }
            let cs = CGColorSpace(name: CGColorSpace.sRGB)!
            let ctx = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let cgImg = ctx.makeImage()!
            let limitedData = JPEGExporter.encodeJPEGData(cgImage: cgImg, baseProperties: [:], targetQuality: 0.95, maxFileSizeMB: 0.05)
            try check(limitedData != nil && limitedData!.count <= 52_000, "Max file size 0.05MB caps JPEG (got \(limitedData?.count ?? -1) bytes)")

            // 10b. Unified Single-Render Master-Print Export (1:1 crop + companion Lanczos downscale + EXIF dimension sync + Wide-Gamut Display P3)
            let engine = try RenderEngine()
            let exporter = JPEGExporter()
            let srcW = 600, srcH = 400
            let linDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: srcW, height: srcH, mipmapped: false)
            linDesc.usage = [.shaderRead]
            let wideGamutTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: linDesc))
            // Out-of-sRGB-gamut Display P3 emerald green in extendedLinearSRGB: (-0.18, 0.83, -0.063) -> pure P3 ~(0, 0.80, 0)
            let rP3 = Float16(-0.18).bitPattern
            let gP3 = Float16(0.83).bitPattern
            let bP3 = Float16(-0.063).bitPattern
            let aOne = Float16(1.0).bitPattern
            var wgBytes = [UInt16](repeating: 0, count: srcW * srcH * 4)
            for i in stride(from: 0, to: wgBytes.count, by: 4) {
                wgBytes[i] = rP3; wgBytes[i + 1] = gP3; wgBytes[i + 2] = bP3; wgBytes[i + 3] = aOne
            }
            wgBytes.withUnsafeBytes { ptr in
                wideGamutTex.replace(region: MTLRegionMake2D(0, 0, srcW, srcH), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: srcW * 8)
            }

            var crop1x1Params = EditParameters()
            crop1x1Params.geometry = GeometrySettings(cropX: 1.0 / 6.0, cropY: 0.0, cropWidth: 2.0 / 3.0, cropHeight: 1.0, aspectRatio: .ratio1x1)
            let staleRawProps: [CFString: Any] = [
                kCGImagePropertyExifDictionary: [
                    kCGImagePropertyExifPixelXDimension: 8256,
                    kCGImagePropertyExifPixelYDimension: 5504
                ] as [CFString: Any]
            ]
            let p3PrimaryDest = tmpDir.appendingPathComponent("master_p3.jpg")
            let p3Spec = JPEGExportSpec(
                resolutionPreset: .custom(400),
                colorSpace: .displayP3,
                quality: 0.98,
                preserveEXIF: true,
                stripGPS: true,
                companion: CompanionExportSpec(resolutionPreset: .custom(200), maxFileSizeMB: nil, suffix: "_200px")
            )
            let p3Pair = try exporter.exportFromLinearTexture(
                sourceTex: wideGamutTex,
                rawProperties: staleRawProps,
                params: crop1x1Params,
                lut: nil,
                spec: p3Spec,
                renderEngine: engine,
                destinationURL: p3PrimaryDest
            )
            let compURL = try XCTUnwrapCompat(p3Pair.companionURL, "Companion JPEG URL returned")
            for (url, expectedDim) in [(p3Pair.primaryURL, 400), (compURL, 200)] {
                let imgSrc = try XCTUnwrapCompat(CGImageSourceCreateWithURL(url as CFURL, nil))
                let props = try XCTUnwrapCompat(CGImageSourceCopyPropertiesAtIndex(imgSrc, 0, nil) as? [CFString: Any])
                let pw = props[kCGImagePropertyPixelWidth] as? Int
                let ph = props[kCGImagePropertyPixelHeight] as? Int
                let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
                let exW = exif?[kCGImagePropertyExifPixelXDimension] as? Int
                let exH = exif?[kCGImagePropertyExifPixelYDimension] as? Int
                try check(pw == expectedDim && ph == expectedDim, "Unified export dimensions \(String(describing: pw))x\(String(describing: ph)) == \(expectedDim)x\(expectedDim)")
                try check(exW == expectedDim && exH == expectedDim, "EXIF PixelX/YDimension synced to \(expectedDim) (got \(String(describing: exW))x\(String(describing: exH)))")
            }

            let srgbDest = tmpDir.appendingPathComponent("master_srgb.jpg")
            let srgbSpec = JPEGExportSpec(resolutionPreset: .custom(200), colorSpace: .sRGB, quality: 0.98)
            let srgbPair = try exporter.exportFromLinearTexture(
                sourceTex: wideGamutTex,
                params: crop1x1Params,
                lut: nil,
                spec: srgbSpec,
                renderEngine: engine,
                destinationURL: srgbDest
            )

            // Decode both JPEGs into extendedSRGB float buffer to verify true Display P3 wide-gamut preservation
            let extLinear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            let extSRGB = CGColorSpace(name: CGColorSpace.extendedSRGB)!
            let readCtx = CIContext(options: [.workingColorSpace: extLinear, .workingFormat: CIFormat.RGBAh])
            func readExtendedCenterRed(_ url: URL) throws -> Float {
                let ci = try XCTUnwrapCompat(CIImage(contentsOf: url))
                var rgba = [Float](repeating: 0, count: 4)
                readCtx.render(ci, toBitmap: &rgba, rowBytes: 16, bounds: CGRect(x: 100, y: 100, width: 1, height: 1), format: .RGBAf, colorSpace: extSRGB)
                return rgba[0]
            }
            let p3ExtRed = try readExtendedCenterRed(compURL)
            let srgbExtRed = try readExtendedCenterRed(srgbPair.primaryURL)
            try check(p3ExtRed < -0.25 && srgbExtRed >= -0.02,
                      "Display P3 export preserves genuine out-of-sRGB-gamut chroma (P3 extR=\(p3ExtRed) vs sRGB extR=\(srgbExtRed))")

            print("[PASS] 10. JPEGExporter Unified Master-Print, Companion Lanczos, EXIF Sync, Size Limit & Wide-Gamut P3 (extR=\(String(format: "%.3f", p3ExtRed)))")
        }

        // 11. End-to-End Nikon NEF Pipeline & JPEG Export (when sample RAW exists in workspace)
        let workspaceDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let allScanned = LibraryScanner.scan(urls: [workspaceDir], recursive: true)
        guard let nefURL = allScanned.first else {
            // Still verify Metal RenderEngine with a synthetic linear texture
            let engine = try RenderEngine()
            let synDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 256, height: 256, mipmapped: false)
            synDesc.usage = [.shaderRead]
            let synTex = engine.device.makeTexture(descriptor: synDesc)!
            var p = EditParameters()
            p.exposure = 0.3
            p.halation = HalationSettings(intensity: 0.5, threshold: 0.75, radius: 1.5)
            let out = try engine.render(source: synTex, params: p, lut: catalog.loadLUT(for: "portra400"), blindRecipe: BlindDevelopRecipe.generate(editionNumber: 1, seed: 0x7F3A9C1B))
            try check(out.width == 256 && out.height == 256, "Synthetic Metal GPU render")
            print("[PASS] 11. Metal GPU render (synthetic texture; no sample RAW in workspace)")
            print("=== All checks passed! ===")
            return
        }

        let loader = RAWLoader()
        let meta = try loader.loadMetadata(from: nefURL)
        try check(meta.width > 1000 && meta.height > 1000, "NEF dimensions \(meta.width)x\(meta.height)")
        print("       Loaded metadata: \(meta.summaryLine)")

        let engine = try RenderEngine()
        let proxy = try loader.decodeToLinearTexture(url: nefURL, maxLongEdge: 2048, device: engine.device, ciContext: engine.ciContext)
        try check(max(proxy.width, proxy.height) == 2048, "Proxy long edge 2048, got \(proxy.width)x\(proxy.height)")

        var params = EditParameters()
        params.exposure = 0.5
        params.curves.master = sCurve
        params.splitToning = SplitToning(shadowHue: 0.58, shadowSaturation: 0.25, highlightHue: 0.10, highlightSaturation: 0.20, balance: 0.1)
        params.filmLUT = FilmLUTSettings(selectedPresetID: "portra400", intensity: 0.85, inputSpace: .sRGB)
        params.grain = GrainProfile.medium400.defaultSettings
        params.geometry.straightenDegrees = 5.0
        params.geometry.cropX = 0.05
        params.geometry.cropY = 0.05
        params.geometry.cropWidth = 0.90
        params.geometry.cropHeight = 0.90
        params.geometry.aspectRatio = .ratio3x2

        let portraLUT = BuiltinFilmLUTs.preset(for: "portra400")?.lut
        let rendered = try engine.render(source: proxy, params: params, lut: portraLUT)
        try check(rendered.width > 1000 && rendered.height > 600, "Rendered texture dimensions \(rendered.width)x\(rendered.height)")

        var pixels = [UInt16](repeating: 0, count: rendered.width * rendered.height * 4)
        rendered.getBytes(&pixels, bytesPerRow: rendered.width * 8, from: MTLRegionMake2D(0, 0, rendered.width, rendered.height), mipmapLevel: 0)
        var nonZero = 0
        for i in stride(from: 0, to: pixels.count, by: 400) {
            let r = Float(Float16(bitPattern: pixels[i]))
            let g = Float(Float16(bitPattern: pixels[i + 1]))
            let b = Float(Float16(bitPattern: pixels[i + 2]))
            try check(!r.isNaN && !g.isNaN && !b.isNaN, "No NaN pixels")
            if r > 0.01 || g > 0.01 || b > 0.01 { nonZero += 1 }
        }
        try check(nonZero > 10, "Non-black output")
        print("[PASS] 5a. Metal GPU render pipeline on _GOO4760.NEF (\(rendered.width)x\(rendered.height))")

        let exporter = JPEGExporter()
        let tempDir = FileManager.default.temporaryDirectory
        let webHDURL = tempDir.appendingPathComponent("darkroom_verify_webhd_\(UUID().uuidString).jpg")
        let compactP3URL = tempDir.appendingPathComponent("darkroom_verify_p3_\(UUID().uuidString).jpg")
        defer {
            try? FileManager.default.removeItem(at: webHDURL)
            try? FileManager.default.removeItem(at: compactP3URL)
        }

        try exporter.export(
            rawURL: nefURL, metadata: meta, params: params, lut: portraLUT,
            spec: JPEGExportSpec(resolutionPreset: .resWebHD, colorSpace: .sRGB, quality: 0.92, preserveEXIF: true, stripGPS: true),
            renderEngine: engine, destinationURL: webHDURL
        )
        let src1 = CGImageSourceCreateWithURL(webHDURL as CFURL, nil)!
        let props1 = CGImageSourceCopyPropertiesAtIndex(src1, 0, nil) as! [CFString: Any]
        let w1 = props1[kCGImagePropertyPixelWidth] as! Int
        let h1 = props1[kCGImagePropertyPixelHeight] as! Int
        try check(max(w1, h1) == 2048, "WebHD long edge 2048, got \(w1)x\(h1)")
        try check(props1[kCGImagePropertyProfileName] != nil, "sRGB ICC profile embedded")
        try check(props1[kCGImagePropertyExifDictionary] != nil, "EXIF preserved")

        try exporter.export(
            rawURL: nefURL, metadata: meta, params: params, lut: portraLUT,
            spec: JPEGExportSpec(resolutionPreset: .resCompact, colorSpace: .displayP3, quality: 0.85, preserveEXIF: true, stripGPS: true),
            renderEngine: engine, destinationURL: compactP3URL
        )
        let src2 = CGImageSourceCreateWithURL(compactP3URL as CFURL, nil)!
        let props2 = CGImageSourceCopyPropertiesAtIndex(src2, 0, nil) as! [CFString: Any]
        let w2 = props2[kCGImagePropertyPixelWidth] as! Int
        let h2 = props2[kCGImagePropertyPixelHeight] as! Int
        try check(max(w2, h2) == 1200, "Compact long edge 1200, got \(w2)x\(h2)")
        try check(props2[kCGImagePropertyProfileName] != nil, "Display P3 ICC profile embedded")
        print("[PASS] 5b. Multi-spec JPEG export (Web HD sRGB \(w1)x\(h1) & Compact P3 \(w2)x\(h2))")

        // 6. LibraryScanner
        let scanned = LibraryScanner.scan(urls: [workspaceDir], recursive: true)
        try check(!scanned.isEmpty, "LibraryScanner finds RAW files")
        try check(scanned.allSatisfy { RAWLoader.isSupportedRAW(url: $0) }, "LibraryScanner excludes non-RAW files")
        print("[PASS] 6. LibraryScanner (\(scanned.count) RAW file(s) found)")

        // 7. Fast Thumbnail Extraction
        let thumb = loader.loadThumbnail(from: nefURL, maxPixelSize: 480)
        try check(thumb != nil, "RAWLoader.loadThumbnail should extract valid CGImage")
        if let t = thumb {
            try check(max(t.width, t.height) <= 480 && max(t.width, t.height) >= 120, "Thumbnail size \(t.width)x\(t.height)")
            print("[PASS] 7. RAWLoader.loadThumbnail (\(t.width)x\(t.height))")
        }

        // 8. CatalogStore Persistence Round-Trip
        let catalogURL = tempDir.appendingPathComponent("darkroom_catalog_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: catalogURL) }
        let store1 = CatalogStore(storeURL: catalogURL)
        store1.update(url: nefURL, flag: .picked, rating: 5, edits: params)
        store1.save()

        let store2 = CatalogStore(storeURL: catalogURL)
        let reloaded = store2.record(for: nefURL)
        try check(reloaded.flag == .picked, "CatalogStore flag round-trip")
        try check(reloaded.rating == 5, "CatalogStore rating round-trip")
        try check(reloaded.edits == params, "CatalogStore EditParameters round-trip")
        print("[PASS] 8. CatalogStore persistence round-trip")

        // 9. HaldCLUT Identity Accuracy & Library Integration
        let haldDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("HaldCLUT")
        let identityURL = haldDir.appendingPathComponent("Hald_CLUT_Identity_12.tif")
        if FileManager.default.fileExists(atPath: identityURL.path) {
            let idLUT = try LUTParser.parseHaldCLUT(url: identityURL, maxCubeSize: 48)
            let s = idLUT.size
            try check(s == 48, "HaldCLUT downsampled size 48, got \(s)")
            let c000 = idLUT.data[0]
            let c100 = idLUT.data[(s - 1)]
            let c010 = idLUT.data[(s - 1) * s]
            let c001 = idLUT.data[(s - 1) * s * s]
            let c111 = idLUT.data[s * s * s - 1]
            try checkEqual(c000.x, 0, accuracy: 0.02, "Identity (0,0,0) R")
            try checkEqual(c100.x, 1, accuracy: 0.02, "Identity (1,0,0) R")
            try checkEqual(c100.y, 0, accuracy: 0.02, "Identity (1,0,0) G")
            try checkEqual(c010.y, 1, accuracy: 0.02, "Identity (0,1,0) G")
            try checkEqual(c010.z, 0, accuracy: 0.02, "Identity (0,1,0) B")
            try checkEqual(c001.z, 1, accuracy: 0.02, "Identity (0,0,1) B")
            try checkEqual(c111.x, 1, accuracy: 0.02, "Identity (1,1,1) R")
            try checkEqual(c111.y, 1, accuracy: 0.02, "Identity (1,1,1) G")
            try checkEqual(c111.z, 1, accuracy: 0.02, "Identity (1,1,1) B")

            let catalog = CuratedFilmCatalog()
            try check(CuratedFilmCatalog.allStocks.count == 49, "CuratedFilmCatalog has 49 stocks")
            for stock in CuratedFilmCatalog.allStocks {
                let lut = catalog.loadLUT(for: stock.id)
                try check(lut != nil && (lut?.size ?? 0) == 48, "Curated bundled .dlut \(stock.code) (\(stock.name)) size 48")
                if stock.category == .blackAndWhite, let bwData = lut?.data {
                    for i in stride(from: 0, to: bwData.count, by: 257) {
                        let v = bwData[i]
                        try check(abs(v.x - v.y) < 1e-4 && abs(v.y - v.z) < 1e-4, "B&W stock \(stock.code) must be pure monochrome")
                    }
                }
            }

            var halationParams = params
            halationParams.halation = HalationSettings(intensity: 0.6, threshold: 0.75, radius: 1.5)
            let curatedLUT = catalog.loadLUT(for: "portra400")
            let halationRendered = try engine.render(source: proxy, params: halationParams, lut: curatedLUT)
            try check(halationRendered.width > 1000, "Curated + Halation render succeeded")

            let hist = engine.computeHistogram(from: halationRendered)
            try check(hist.luma.count == 64 && (hist.luma.max() ?? 0) > 0.5, "Histogram computed cleanly")
            print("[PASS] 9. HaldCLUT identity, Curated 12-stock Catalog, GPU Halation & Histogram")

            // 10. Full-Resolution Native RAW Decode + .private GPU Render
            let fullResSource = try loader.decodeToLinearTexture(url: nefURL, maxLongEdge: nil, device: engine.device, ciContext: engine.ciContext)
            try check(max(fullResSource.width, fullResSource.height) == max(meta.width, meta.height), "Full-res decode matches native \(meta.width)x\(meta.height)")
            let fullResOut = try engine.render(source: fullResSource, params: halationParams, lut: curatedLUT, targetMaxLongEdge: nil, storageMode: .private)
            try check(fullResOut.width > 4000 && fullResOut.height > 3000, "Full-res .private render \(fullResOut.width)x\(fullResOut.height)")
            print("[PASS] 10. Native full-res RAW decode & .private Metal render (\(fullResOut.width)x\(fullResOut.height))")

            // 11. One-of-One Blind Print (Orthogonal Probabilities, Unique Outputs & EXIF Stamp)
            var sawLeakOnly = false
            var sawDustOnly = false
            var sawUnevenOnly = false
            var sawClean = false
            for i in 1...200 {
                let r = BlindDevelopRecipe.generate(editionNumber: i, seed: UInt32(i * 7919))
                let hasLeak = r.leakIntensity > 0.001
                let hasDust = r.dustCount > 0
                let hasFiber = r.fiberCount > 0
                let hasUneven = r.unevenStrength > 0.001
                if hasLeak && !hasDust { sawLeakOnly = true }
                if hasDust && !hasLeak { sawDustOnly = true }
                if hasUneven && !hasLeak { sawUnevenOnly = true }
                if !hasLeak && !hasDust && !hasFiber && !hasUneven && r.scratchCount == 0 { sawClean = true }
            }
            try check(sawLeakOnly && sawDustOnly && sawUnevenOnly && sawClean, "Orthogonal probabilities produce independent combinations")

            let recipeA = BlindDevelopRecipe.generate(editionNumber: 1, seed: 0x7F3A9C1B)
            let recipeB = BlindDevelopRecipe.generate(editionNumber: 2, seed: 0x12AB45CD)
            let blindURLA = tempDir.appendingPathComponent("darkroom_blind_A_\(UUID().uuidString).jpg")
            let blindURLB = tempDir.appendingPathComponent("darkroom_blind_B_\(UUID().uuidString).jpg")
            defer {
                try? FileManager.default.removeItem(at: blindURLA)
                try? FileManager.default.removeItem(at: blindURLB)
            }

            let blindSpec = JPEGExportSpec(resolutionPreset: .resCompact, colorSpace: .sRGB, quality: 0.90, preserveEXIF: true, stripGPS: true, oneOfOnePrint: true)
            try exporter.export(rawURL: nefURL, metadata: meta, params: params, lut: curatedLUT, spec: blindSpec, renderEngine: engine, destinationURL: blindURLA, blindRecipe: recipeA)
            try exporter.export(rawURL: nefURL, metadata: meta, params: params, lut: curatedLUT, spec: blindSpec, renderEngine: engine, destinationURL: blindURLB, blindRecipe: recipeB)

            let bytesA = try Data(contentsOf: blindURLA)
            let bytesB = try Data(contentsOf: blindURLB)
            try check(bytesA != bytesB, "Two One-of-One exports of same RAW must be distinct")

            let blindSrcA = try XCTUnwrapCompat(CGImageSourceCreateWithURL(blindURLA as CFURL, nil))
            let blindPropsA = try XCTUnwrapCompat(CGImageSourceCopyPropertiesAtIndex(blindSrcA, 0, nil) as? [CFString: Any])
            let exifA = blindPropsA[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let commentA = exifA?[kCGImagePropertyExifUserComment] as? String ?? ""
            try check(commentA.contains("#0001") && commentA.contains("7F3A-9C1B"), "EXIF UserComment contains Edition & Seed: \(commentA)")
            print("[PASS] 11. One-of-One Blind Print (unique exports + EXIF stamp: \(recipeA.formattedEdition) / \(recipeA.formattedSeed))")
        }

        print("=== All checks passed! ===")
    }
}
