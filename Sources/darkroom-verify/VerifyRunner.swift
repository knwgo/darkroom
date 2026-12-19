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

        // CustomAspectRatio & backwards-compatible CropAspectRatio Codable round-trips
        let xpan = CustomAspectRatio(width: 65, height: 24)
        let scope = CustomAspectRatio(width: 2.39, height: 1)
        try check(xpan.displayLabel == "65:24", "Integer custom aspect formats cleanly (got \(xpan.displayLabel))")
        try check(scope.displayLabel == "2.39:1", "Decimal custom aspect formats cleanly (got \(scope.displayLabel))")
        try check(abs((CropAspectRatio.custom(xpan).fixedRatio ?? 0) - 65.0 / 24.0) < 1e-5, "Custom fixedRatio matches W/H")
        try check(CustomAspectRatio.isValid(width: 21, height: 9) && !CustomAspectRatio.isValid(width: 100, height: 1) && !CustomAspectRatio.isValid(width: -3, height: 2), "CustomAspectRatio validation bounds 1:10..10:1")

        let legacyJSON = #"{"rotationSteps90":0,"straightenDegrees":0,"cropX":0,"cropY":0,"cropWidth":1,"cropHeight":1,"aspectRatio":"3:2"}"#.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(GeometrySettings.self, from: legacyJSON)
        try check(decodedLegacy.aspectRatio == .ratio3x2, "Legacy JSON raw string decodes to .ratio3x2")

        let customGeo = GeometrySettings(cropX: 0, cropY: 0.2, cropWidth: 1, cropHeight: 0.6, aspectRatio: .custom(scope))
        let encodedCustom = try JSONEncoder().encode(customGeo)
        let decodedCustom = try JSONDecoder().decode(GeometrySettings.self, from: encodedCustom)
        try check(decodedCustom == customGeo && decodedCustom.aspectRatio == .custom(scope), "Custom aspect ratio GeometrySettings round-trips through JSON")

        var customRotGeo = customGeo
        customRotGeo.rotate90(clockwise: true)
        try check(customRotGeo.aspectRatio == .free, "Rotating non-square custom crop transitions aspectRatio to .free")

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

        // 5. Curated 69-Stock Bundled .dlut Catalog & B&W Neutrality (zero HaldCLUT/ dependency)
        let catalog = CuratedFilmCatalog()
        try check(CuratedFilmCatalog.allStocks.count == 69, "CuratedFilmCatalog has 69 stocks")
        let uniqueIDs = Set(CuratedFilmCatalog.allStocks.map(\.id))
        let uniqueCodes = Set(CuratedFilmCatalog.allStocks.map(\.code))
        try check(uniqueIDs.count == CuratedFilmCatalog.allStocks.count, "All stock IDs must be unique")
        try check(uniqueCodes.count == CuratedFilmCatalog.allStocks.count, "All stock codes must be unique")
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
        let processCounts = Dictionary(grouping: CuratedFilmCatalog.allStocks, by: \.process).mapValues(\.count)
        try check(processCounts[.colorNegative] == 26, "Expected 26 C-41 color negative stocks, got \(processCounts[.colorNegative] ?? 0)")
        try check(processCounts[.cinemaNegative] == 9, "Expected 9 ECN-2 cinema negative stocks, got \(processCounts[.cinemaNegative] ?? 0)")
        try check(processCounts[.bwNegative] == 16, "Expected 16 B&W negative stocks, got \(processCounts[.bwNegative] ?? 0)")
        try check(processCounts[.slide] == 12, "Expected 12 slide stocks, got \(processCounts[.slide] ?? 0)")
        try check(processCounts[.instant] == 6, "Expected 6 instant stocks, got \(processCounts[.instant] ?? 0)")
        print("[PASS] 5. CuratedFilmCatalog (69 stocks: 26 C-41, 9 ECN-2 cine, 16 B&W neg, 12 slide, 6 instant; size 48)")

        // 6. Orthogonal BlindDevelopRecipe Probabilities
        var sawLeakOnly = false, sawDustOnly = false, sawUnevenOnly = false, sawClean = false
        for i in 1...200 {
            let r = BlindDevelopRecipe.generate(editionNumber: i, seed: UInt32(i * 7919))
            try check(r.remjetStrength == 0 && !r.isCinemaGateScratch, "Non-cinema C-41 must never generate ECN-2 remjet or cinema gate scratches")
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

        // 6b. ECN-2 Cinema BlindDevelopRecipe probabilities (rare remjet + cinema gate scratch)
        var cineRemjetHits = 0
        var cineGateScratchHits = 0
        for i in 1...400 {
            let rc = BlindDevelopRecipe.generate(editionNumber: i, seed: UInt32(i * 104729), process: .cinemaNegative)
            if rc.remjetStrength > 0.001 { cineRemjetHits += 1 }
            if rc.isCinemaGateScratch { cineGateScratchHits += 1 }
        }
        try check(cineRemjetHits >= 25 && cineRemjetHits <= 95,
                  "ECN-2 edge remjet residue must remain rare (~14%, got \(cineRemjetHits)/400)")
        try check(cineGateScratchHits >= 50 && cineGateScratchHits <= 135,
                  "ECN-2 cinema gate scratch rate must stay restrained (~22%, got \(cineGateScratchHits)/400)")
        let remjetSample = BlindDevelopRecipe(editionNumber: 7, seed: 0x5219BEEF, scratchCount: 1, scratchIntensity: 0.5, scratchHorizontal: true, isCinemaGateScratch: true, remjetStrength: 0.35, remjetEdge: 2, remjetSpan: 0.36)
        try check(remjetSample.summary(isChinese: true).contains("边缘碳粉残迹") && remjetSample.summary(isChinese: true).contains("电影片门过片划痕"),
                  "ECN-2 recipe Chinese summary includes remjet & cinema gate labels")
        try check(remjetSample.exifNotes.contains("Edge Remjet Residue") && remjetSample.exifNotes.contains("Cinema Gate Scratch"),
                  "ECN-2 recipe EXIF notes include remjet & cinema gate labels")
        print("[PASS] 6. BlindDevelopRecipe orthogonal probabilities & EXIF stamp (\(sampleStamp); ECN-2 remjet=\(cineRemjetHits)/400, gateScratch=\(cineGateScratchHits)/400)")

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
            /// Realistically sized solid frame (default 4096x2731) for grain tests: grain is area-integrated on the
            /// film plane, so a 64px frame correctly shows almost no grain.
            func makeGrainFrame(_ v: Float, width: Int = 4096, height: Int = 2731) -> MTLTexture {
                let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
                desc.usage = [.shaderRead]
                let tex = engine.device.makeTexture(descriptor: desc)!
                let hv = Float16(v).bitPattern, ah = Float16(1.0).bitPattern
                var row = [UInt16](repeating: 0, count: width * 4)
                for i in stride(from: 0, to: row.count, by: 4) { row[i] = hv; row[i + 1] = hv; row[i + 2] = hv; row[i + 3] = ah }
                for y in 0..<height {
                    tex.replace(region: MTLRegionMake2D(0, y, width, 1), mipmapLevel: 0, withBytes: row, bytesPerRow: width * 8)
                }
                return tex
            }
            func readPatch(_ tex: MTLTexture, x: Int, y: Int, size: Int) -> [UInt16] {
                var px = [UInt16](repeating: 0, count: size * size * 4)
                tex.getBytes(&px, bytesPerRow: size * 8, from: MTLRegionMake2D(x, y, size, size), mipmapLevel: 0)
                return px
            }
            func patchStats(_ px: [UInt16], nanLabel: String) throws -> (meanR: Float, stdR: Float) {
                let n = px.count / 4
                var sum: Float = 0
                for i in stride(from: 0, to: px.count, by: 4) {
                    let r = Float(Float16(bitPattern: px[i]))
                    try check(!r.isNaN, nanLabel)
                    sum += r
                }
                let mean = sum / Float(n)
                var v: Float = 0
                for i in stride(from: 0, to: px.count, by: 4) {
                    let d = Float(Float16(bitPattern: px[i])) - mean
                    v += d * d
                }
                return (mean, sqrt(v / Float(n)))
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

            // 8d. Split Toning guards pure black & pure paper white
            let blackTex = makeSolidTex(0.0, 0.0, 0.0)
            let paperWhiteTex = makeSolidTex(6.5, 6.5, 6.5)
            var stParams = EditParameters()
            stParams.splitToning = SplitToning(shadowHue: 0.58, shadowSaturation: 1.0, highlightHue: 0.10, highlightSaturation: 1.0, balance: 0.0)
            let blk = try sampleCenter(try engine.render(source: blackTex, params: stParams, lut: nil))
            let wht = try sampleCenter(try engine.render(source: paperWhiteTex, params: stParams, lut: nil))
            try check(max(blk.0, max(blk.1, blk.2)) < 0.01, "Split Toning keeps pure black clean (\(blk))")
            try check(min(wht.0, min(wht.1, wht.2)) > 0.96, "Split Toning keeps pure paper white clean (\(wht))")

            // 8d-2. Split Toning Balance polarity: negative (left) favors Shadows; positive (right) favors Highlights
            var balNeg = EditParameters()
            balNeg.splitToning = SplitToning(shadowHue: 0.66, shadowSaturation: 0.85, highlightHue: 0.02, highlightSaturation: 0.85, balance: -1.0)
            var balPos = balNeg
            balPos.splitToning.balance = 1.0
            let midBalNeg = try sampleCenter(try engine.render(source: grayTex, params: balNeg, lut: nil))
            let midBalPos = try sampleCenter(try engine.render(source: grayTex, params: balPos, lut: nil))
            try check(midBalNeg.2 > midBalNeg.0 + 0.04, "Split Toning balance -1.0 (left) favors Shadows tint (\(midBalNeg))")
            try check(midBalPos.0 > midBalPos.2 + 0.04, "Split Toning balance +1.0 (right) favors Highlights tint (\(midBalPos))")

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

            // 8j. Scene-referred H&D Filmic Base Curve: luminous diffuse white (+2.3 EV) with smooth headroom & vivid warm highlights
            let nearWhiteOut = try sampleCenter(try engine.render(source: makeSolidTex(0.90, 0.90, 0.90), params: EditParameters(), lut: nil)).0
            try check(nearWhiteOut > 0.87 && nearWhiteOut < 0.94, "Original RAW 0.90 linear (+2.3 EV) sits in luminous filmic highlight band with headroom (\(nearWhiteOut))")
            let hdrRedOut = try sampleCenter(try engine.render(source: makeSolidTex(1.50, 0.30, 0.10), params: EditParameters(), lut: nil))
            func srgbToLin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            try check(hdrRedOut.0 > 0.94 && srgbToLin(hdrRedOut.1) > 0.25 && srgbToLin(hdrRedOut.2) < 0.14,
                      "Filmic hybrid highlight map rolls intense R without crushing G or washing B milky (got \(hdrRedOut))")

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
                try check(gpuHist.luma.count == 128 && (gpuHist.luma.max() ?? 0) > 0.99, "GPU histogram normalized cleanly")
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

            // Grain preservation inside leaked region (pre-grain injection).
            // Film grain is area-integrated on the film plane (Selwyn), so it is only measurable on a
            // realistically sized frame: render a 4096px gray frame and inspect a 512px tall band across the leak falloff.
            let bigGray = makeGrainFrame(0.18)
            let leakOnlyBig = try engine.render(source: bigGray, params: EditParameters(), lut: nil, blindRecipe: physicsRecipe)
            var leakGrainParams = EditParameters()
            leakGrainParams.grain = GrainProfile.medium400.defaultSettings
            let leakGrainOut = try engine.render(source: bigGray, params: leakGrainParams, lut: nil, blindRecipe: physicsRecipe)
            var physBigPx: [UInt16] = []
            var lgPx: [UInt16] = []
            for bx in stride(from: 0, to: 4096, by: 512) {
                physBigPx += readPatch(leakOnlyBig, x: bx, y: 1100, size: 512)
                lgPx += readPatch(leakGrainOut, x: bx, y: 1100, size: 512)
            }
            var leakDiffSq: Double = 0
            var leakDiffN = 0
            var minPhysLum: Float = 999
            var maxPhysLum: Float = -999
            for i in stride(from: 0, to: lgPx.count, by: 4) {
                let r0 = Float(Float16(bitPattern: physBigPx[i]))
                let g0 = Float(Float16(bitPattern: physBigPx[i + 1]))
                let b0 = Float(Float16(bitPattern: physBigPx[i + 2]))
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

            // 8h. Film Grain: zero-bias mean, perceptible stdDev, and B&W monochrome neutrality (full-res 4096px frame)
            var grainParams = EditParameters()
            grainParams.grain = GrainProfile.medium400.defaultSettings
            let grainTex = try engine.render(source: bigGray, params: grainParams, lut: nil)
            let grainPx = readPatch(grainTex, x: 1792, y: 1100, size: 512)
            let grainStats = try patchStats(grainPx, nanLabel: "Grain pixel must not be NaN")
            let meanR = grainStats.meanR
            let stdR = grainStats.stdR
            try check(abs(meanR - lumaBase) < 0.02, "Grain preserves mean luminance (\(lumaBase) vs \(meanR))")
            try check(stdR > 0.010 && stdR < 0.08, "Grain stdDev is perceptible and controlled (std=\(stdR))")

            var monoGrainParams = EditParameters()
            monoGrainParams.grain = GrainProfile.silverMono.defaultSettings
            let monoSample = try sampleCenter(try engine.render(source: grayTex, params: monoGrainParams, lut: nil))
            try check(abs(monoSample.0 - monoSample.1) < 1e-4 && abs(monoSample.1 - monoSample.2) < 1e-4, "Silver Mono grain preserves R=G=B neutrality (\(monoSample))")

            // 8h-2. Selwyn resolution consistency: grain rendered at 2048px must match the 4096px render
            // box-downsampled 2x (Kodak E-58 / Selwyn sigma*sqrt(A) law) instead of aliasing into per-pixel noise.
            let smallGray = makeGrainFrame(0.18, width: 2048, height: 1365)
            let smallGrainPx = readPatch(try engine.render(source: smallGray, params: grainParams, lut: nil), x: 896, y: 550, size: 256)
            let smallStd = try patchStats(smallGrainPx, nanLabel: "Small grain pixel must not be NaN").stdR
            var boxed = [UInt16](repeating: 0, count: 256 * 256 * 4)
            for y in 0..<256 {
                for x in 0..<256 {
                    var acc: Float = 0
                    for dy in 0..<2 { for dx in 0..<2 {
                        acc += Float(Float16(bitPattern: grainPx[((y * 2 + dy) * 512 + x * 2 + dx) * 4]))
                    } }
                    boxed[(y * 256 + x) * 4] = Float16(acc / 4).bitPattern
                }
            }
            let boxedStd = try patchStats(boxed, nanLabel: "Boxed grain must not be NaN").stdR
            let selwynRatio = smallStd / max(boxedStd, 1e-6)
            try check(selwynRatio > 0.85 && selwynRatio < 1.18, "2048px grain matches 4096px grain downsampled 2x (ratio=\(selwynRatio), \(smallStd) vs \(boxedStd))")

            // 8h-3. Natural tone grain curve: graininess is most apparent in the lighter middle tones (Kodak),
            // while paper white stays clean and deep shadows stay quiet.
            func grainStd(atLinear v: Float) throws -> Float {
                let tex = try engine.render(source: makeGrainFrame(v, width: 4096, height: 512), params: grainParams, lut: nil)
                let stats = try patchStats(readPatch(tex, x: 1792, y: 0, size: 512), nanLabel: "Tone grain NaN")
                return stats.stdR
            }
            let stdShadow = try grainStd(atLinear: 0.02)
            let stdMid = try grainStd(atLinear: 0.18)
            let stdLightMid = try grainStd(atLinear: 0.50)
            let stdWhite = try grainStd(atLinear: 4.8)
            try check(stdLightMid > stdMid && stdMid > stdShadow, "Grain peaks in lighter midtones (shadow \(stdShadow) < mid \(stdMid) < light-mid \(stdLightMid))")
            try check(stdWhite < stdMid * 0.25, "Paper white stays clean (white \(stdWhite) vs mid \(stdMid))")

            // 8h-4. Digital crop is the final photograph: a 50% crop rendered at the same output size keeps the
            // same grain as the uncropped frame (grain is anchored to the finished frame, not magnified by crop).
            var cropGrainParams = grainParams
            cropGrainParams.geometry.cropX = 0.25
            cropGrainParams.geometry.cropY = 0.25
            cropGrainParams.geometry.cropWidth = 0.5
            cropGrainParams.geometry.cropHeight = 0.5
            let cropStd = try patchStats(readPatch(try engine.render(source: bigGray, params: cropGrainParams, lut: nil), x: 896, y: 550, size: 256), nanLabel: "Crop grain NaN").stdR
            let uncropStd = try patchStats(readPatch(try engine.render(source: bigGray, params: grainParams, lut: nil, targetMaxLongEdge: 2048), x: 896, y: 550, size: 256), nanLabel: "Uncrop grain NaN").stdR
            let cropRatio = cropStd / max(uncropStd, 1e-6)
            try check(cropRatio > 0.92 && cropRatio < 1.08, "Cropped photo keeps the same grain at equal output size (ratio=\(cropRatio), \(cropStd) vs \(uncropStd))")

            // 8h-5. Per-photo grainSeed: distinct seeds produce spatially independent grain fields with matching stats,
            // while identical seeds remain bit-exact deterministic.
            let seedA = RenderEngine.grainSeed(for: URL(fileURLWithPath: "/tmp/DSC_0001.NEF"))
            let seedB = RenderEngine.grainSeed(for: URL(fileURLWithPath: "/tmp/DSC_0002.NEF"))
            try check(seedA != 0 && seedB != 0 && seedA != seedB, "RenderEngine.grainSeed produces distinct non-zero seeds (\(seedA) vs \(seedB))")
            let gSeedA1 = readPatch(try engine.render(source: smallGray, params: grainParams, lut: nil, grainSeed: seedA), x: 896, y: 550, size: 128)
            let gSeedA2 = readPatch(try engine.render(source: smallGray, params: grainParams, lut: nil, grainSeed: seedA), x: 896, y: 550, size: 128)
            let gSeedB  = readPatch(try engine.render(source: smallGray, params: grainParams, lut: nil, grainSeed: seedB), x: 896, y: 550, size: 128)
            var maxSameDiff: Float = 0
            var sumCrossDiff: Float = 0
            let seedPxCount = 128 * 128
            for i in stride(from: 0, to: gSeedA1.count, by: 4) {
                let a1 = Float(Float16(bitPattern: gSeedA1[i]))
                let a2 = Float(Float16(bitPattern: gSeedA2[i]))
                let b1 = Float(Float16(bitPattern: gSeedB[i]))
                maxSameDiff = max(maxSameDiff, abs(a1 - a2))
                sumCrossDiff += abs(a1 - b1)
            }
            let meanCrossDiff = sumCrossDiff / Float(seedPxCount)
            try check(maxSameDiff < 1e-6, "Identical grainSeed is bit-exact deterministic (diff=\(maxSameDiff))")
            try check(meanCrossDiff > smallStd * 0.5, "Distinct grainSeeds produce independent grain patterns (meanDiff=\(meanCrossDiff), std=\(smallStd))")

            // 8h-6. Grain Roughness monotonicity: 0% -> 50% -> 100% must strictly increase edge acutance & RMS
            // at both 4096px and 2048px (never inverted or U-dipped).
            func grainAcutanceAndStd(tex: MTLTexture, x: Int, y: Int, size: Int) throws -> (std: Float, acut: Float) {
                let patch = readPatch(tex, x: x, y: y, size: size)
                let stats = try patchStats(patch, nanLabel: "Roughness grain NaN")
                var diffSqSum: Float = 0
                var diffCount = 0
                for py in 0..<size {
                    for px in 0..<(size - 1) {
                        let a = Float(Float16(bitPattern: patch[(py * size + px) * 4]))
                        let b = Float(Float16(bitPattern: patch[(py * size + px + 1) * 4]))
                        let d = a - b
                        diffSqSum += d * d
                        diffCount += 1
                    }
                }
                return (stats.stdR, sqrt(diffSqSum / Float(max(1, diffCount))))
            }
            func measureRoughness(_ r: Float, source: MTLTexture, x: Int, y: Int, size: Int) throws -> (std: Float, acut: Float) {
                var rp = grainParams
                rp.grain.roughness = r
                let out = try engine.render(source: source, params: rp, lut: nil)
                return try grainAcutanceAndStd(tex: out, x: x, y: y, size: size)
            }
            let r4k00 = try measureRoughness(0.0, source: bigGray, x: 1792, y: 1100, size: 256)
            let r4k50 = try measureRoughness(0.5, source: bigGray, x: 1792, y: 1100, size: 256)
            let r4k10 = try measureRoughness(1.0, source: bigGray, x: 1792, y: 1100, size: 256)
            try check(r4k00.acut < r4k50.acut && r4k50.acut < r4k10.acut && r4k10.acut > r4k00.acut * 1.8,
                      "4096px grain roughness strictly increases edge acutance (0%=\(r4k00.acut) < 50%=\(r4k50.acut) < 100%=\(r4k10.acut))")
            try check(r4k00.std < r4k50.std && r4k50.std < r4k10.std,
                      "4096px grain roughness strictly increases RMS (0%=\(r4k00.std) < 50%=\(r4k50.std) < 100%=\(r4k10.std))")
            let r2k00 = try measureRoughness(0.0, source: smallGray, x: 896, y: 550, size: 256)
            let r2k50 = try measureRoughness(0.5, source: smallGray, x: 896, y: 550, size: 256)
            let r2k10 = try measureRoughness(1.0, source: smallGray, x: 896, y: 550, size: 256)
            try check(r2k00.acut < r2k50.acut && r2k50.acut < r2k10.acut,
                      "2048px grain roughness strictly increases edge acutance (0%=\(r2k00.acut) < 50%=\(r2k50.acut) < 100%=\(r2k10.acut))")
            try check(r2k00.std < r2k50.std && r2k50.std < r2k10.std,
                      "2048px grain roughness strictly increases RMS (0%=\(r2k00.std) < 50%=\(r2k50.std) < 100%=\(r2k10.std))")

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
            let softGrainTex = try engine.render(source: bigGray, params: softOpticsGrainParams, lut: nil)
            let softGrainPx = readPatch(softGrainTex, x: 1792, y: 1100, size: 512)
            let sgStd = try patchStats(softGrainPx, nanLabel: "Soft-optics grain NaN").stdR
            try check(sgStd > stdR * 0.85, "Film grain runs after soft-lens de-sharpen & negative clarity so grain remains crisp (std=\(sgStd))")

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

            let nearPeakWhite = try engine.render(source: makeSolidTex(4.8, 4.8, 4.8), params: EditParameters(), lut: nil)
            let peakHist = engine.computeHistogram(from: nearPeakWhite)
            try check(peakHist.luma[127] > 0.99, "Equal-width 128-bin histogram places near-white highlights into top bin 127 (got \(peakHist.luma[127]))")

            // Spike-resistant histogram normalization: 80% pure black silhouette + 20% mid-gray must keep midtones legible!
            let silDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 128, height: 128, mipmapped: false)
            silDesc.usage = [.shaderRead]
            let silTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: silDesc))
            var silBytes = [UInt16](repeating: 0, count: 128 * 128 * 4)
            let mid16 = Float16(0.22).bitPattern
            for y in 0..<128 {
                let v = (y < 26) ? mid16 : UInt16(0) // 20% midtone sky, 80% black silhouette
                for x in 0..<128 {
                    let i = (y * 128 + x) * 4
                    silBytes[i] = v; silBytes[i + 1] = v; silBytes[i + 2] = v; silBytes[i + 3] = oneF16
                }
            }
            silTex.replace(region: MTLRegionMake2D(0, 0, 128, 128), mipmapLevel: 0, withBytes: silBytes, bytesPerRow: 128 * 8)
            let silRendered = try engine.render(source: silTex, params: EditParameters(), lut: nil)
            let silHist = engine.computeHistogram(from: silRendered)
            let silInteriorMax = silHist.luma[8..<120].max() ?? 0
            try check(silHist.luma[0] > 0.99 && silInteriorMax > 0.85,
                      "Histogram excludes edge silhouette spikes so midtones stay clearly readable (bin0=\(silHist.luma[0]), interiorMax=\(silInteriorMax))")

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

            // 8w. Process-aware Highlight Latitude Shoulder:
            //     Color/B&W negatives retain multi-stop highlight gradation (+3.0 vs +4.5 EV) while keeping diffuse white
            //     (0.90 linear) crisp; slide retains punchier highlights; lutIntensity=0 is continuous with Original RAW.
            let portraLUT = catalog.loadLUT(for: "portra400")
            let velviaLUT = catalog.loadLUT(for: "velvia50")
            let hp5LUT = catalog.loadLUT(for: "ilfordHP5")
            var portraParams = EditParameters(); portraParams.filmLUT.selectedPresetID = "portra400"
            var velviaParams = EditParameters(); velviaParams.filmLUT.selectedPresetID = "velvia50"
            var hp5Params = EditParameters(); hp5Params.filmLUT.selectedPresetID = "ilfordHP5"

            let pWhite090 = try sampleCenter(try engine.render(source: makeSolidTex(0.90, 0.90, 0.90), params: portraParams, lut: portraLUT))
            let pEv30 = try sampleCenter(try engine.render(source: makeSolidTex(1.44, 1.44, 1.44), params: portraParams, lut: portraLUT))
            let pEv45 = try sampleCenter(try engine.render(source: makeSolidTex(4.07, 4.07, 4.07), params: portraParams, lut: portraLUT))
            let pLum090 = 0.2126 * pWhite090.0 + 0.7152 * pWhite090.1 + 0.0722 * pWhite090.2
            let pLum30 = 0.2126 * pEv30.0 + 0.7152 * pEv30.1 + 0.0722 * pEv30.2
            let pLum45 = 0.2126 * pEv45.0 + 0.7152 * pEv45.1 + 0.0722 * pEv45.2
            try check(pLum090 > 0.85, "Portra 400 keeps 0.90 linear diffuse white luminous & airy (\(pLum090))")
            try check(pLum45 > pLum30 + 0.015, "Portra 400 retains multi-stop negative highlight latitude (+3.0 EV \(pLum30) -> +4.5 EV \(pLum45))")

            let pEv25 = try sampleCenter(try engine.render(source: makeSolidTex(1.02, 1.02, 1.02), params: portraParams, lut: portraLUT))
            let vEv25 = try sampleCenter(try engine.render(source: makeSolidTex(1.02, 1.02, 1.02), params: velviaParams, lut: velviaLUT))
            let pLum25 = 0.2126 * pEv25.0 + 0.7152 * pEv25.1 + 0.0722 * pEv25.2
            let vLum25 = 0.2126 * vEv25.0 + 0.7152 * vEv25.1 + 0.0722 * vEv25.2
            try check(vLum25 > pLum25 + 0.01, "Slide (Velvia 50) keeps punchier highlight roll-off than color negative (Portra 400) at +2.5 EV (\(vLum25) vs \(pLum25))")

            let hp5Ev25 = try sampleCenter(try engine.render(source: makeSolidTex(1.02, 1.02, 1.02), params: hp5Params, lut: hp5LUT)).0
            let hp5Ev35 = try sampleCenter(try engine.render(source: makeSolidTex(2.04, 2.04, 2.04), params: hp5Params, lut: hp5LUT)).0
            try check(hp5Ev25 < 0.985 && hp5Ev35 > hp5Ev25 + 0.01,
                      "B&W negative (HP5) avoids +2.5 EV hard clip and preserves +3.5 EV gradation (\(hp5Ev25) -> \(hp5Ev35))")

            var zeroIntPortra = portraParams; zeroIntPortra.filmLUT.intensity = 0.0
            let orig144 = try sampleCenter(try engine.render(source: makeSolidTex(1.44, 1.44, 1.44), params: EditParameters(), lut: nil)).0
            let zeroPortra144 = try sampleCenter(try engine.render(source: makeSolidTex(1.44, 1.44, 1.44), params: zeroIntPortra, lut: portraLUT)).0
            try check(abs(orig144 - zeroPortra144) < 1e-3,
                      "Film shoulder blends smoothly to Original RAW at lutIntensity=0 (\(orig144) vs \(zeroPortra144))")

            // 8x. HDR Energy-Aware Halation & Alpha=1.0 Invariant:
            //     16.0 > 4.0 > 1.0 peak spots radiate strictly increasing red-dominated halation rings,
            //     and combined optical post-passes preserve exact alpha = 1.0 on dstTexture.
            func measureSpotHalo(peakLinear: Float, withOptics: Bool = false) throws -> (dR: Float, dG: Float, dB: Float, alpha: Float) {
                let sw = 256, sh = 256
                let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: sw, height: sh, mipmapped: false)
                sd.usage = [.shaderRead]
                let st = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: sd))
                var bytes = [UInt16](repeating: 0, count: sw * sh * 4)
                let bg16 = Float16(0.02).bitPattern
                let pk16 = Float16(peakLinear).bitPattern
                for y in 0..<sh {
                    for x in 0..<sw {
                        let dx = x - sw / 2, dy = y - sh / 2
                        let v = (dx * dx + dy * dy <= 36) ? pk16 : bg16 // radius 6px bright lamp
                        let i = (y * sw + x) * 4
                        bytes[i] = v; bytes[i + 1] = v; bytes[i + 2] = v; bytes[i + 3] = oneF16
                    }
                }
                bytes.withUnsafeBytes { ptr in
                    st.replace(region: MTLRegionMake2D(0, 0, sw, sh), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: sw * 8)
                }
                var hp = EditParameters()
                hp.halation = HalationSettings(mode: .halation, intensity: 0.65, threshold: 0.80, radius: 1.5)
                if withOptics {
                    hp.sharpness = -0.35
                    hp.clarity = 0.25
                    hp.mist = 0.20
                }
                let out = try engine.render(source: st, params: hp, lut: nil)
                var row = [UInt16](repeating: 0, count: sw * 4)
                out.getBytes(&row, bytesPerRow: sw * 8, from: MTLRegionMake2D(0, sh / 2, sw, 1), mipmapLevel: 0)
                let bgIdx = 4 * 4 // far dark background
                let bgR = Float(Float16(bitPattern: row[bgIdx]))
                let bgG = Float(Float16(bitPattern: row[bgIdx + 1]))
                let bgB = Float(Float16(bitPattern: row[bgIdx + 2]))
                let idx = (sw / 2 + 16) * 4 // 10px outside the lamp edge
                return (
                    Float(Float16(bitPattern: row[idx])) - bgR,
                    Float(Float16(bitPattern: row[idx + 1])) - bgG,
                    Float(Float16(bitPattern: row[idx + 2])) - bgB,
                    Float(Float16(bitPattern: row[idx + 3]))
                )
            }
            let h1 = try measureSpotHalo(peakLinear: 1.0)
            let h4 = try measureSpotHalo(peakLinear: 4.0)
            let h16 = try measureSpotHalo(peakLinear: 16.0)
            let hOptics = try measureSpotHalo(peakLinear: 16.0, withOptics: true)
            try check(h4.dR > h1.dR * 3.0 && h16.dR > h4.dR * 1.8,
                      "Halation scales strictly with pre-shoulder HDR energy (1x=\(h1.dR) < 4x=\(h4.dR) < 16x=\(h16.dR))")
            try check(h16.dR > h16.dG * 2.5 && h16.dG > h16.dB * 4.0,
                      "Halation ring is physically red-orange dominated (dR=\(h16.dR), dG=\(h16.dG), dB=\(h16.dB))")
            try check(abs(hOptics.alpha - 1.0) < 1e-3 && hOptics.dR > h1.dR * 4.0,
                      "Combined desharpen+clarity+mist+halation preserves HDR energy & alpha == 1.0 (dR=\(hOptics.dR), a=\(hOptics.alpha))")

            // 8y. Process-Aware Blind-Develop Defect Polarity:
            //     Negatives (Portra/HP5) -> bright white dust/fibers & predominantly dark emulsion scratches;
            //     Slides (Velvia) -> dark dust/fibers & predominantly bright scratches.
            let midBlank = makeSolidTex(0.22, 0.22, 0.22)
            let dustFiberRecipe = BlindDevelopRecipe(
                editionNumber: 1,
                seed: 0x2468ACE1,
                dustCount: 24,
                dustScale: 1.5,
                dustOpacity: 0.85,
                dustBrightRatio: 0.50,
                fiberCount: 4,
                fiberLengthScale: 1.8,
                fiberOpacity: 0.85
            )
            func signedDeltaStats(params p: EditParameters, lut l: LUT3D?, recipe r: BlindDevelopRecipe) throws -> (meanDelta: Float, brightPx: Int, darkPx: Int) {
                let baseTex = try engine.render(source: midBlank, params: p, lut: l)
                let blindTex = try engine.render(source: midBlank, params: p, lut: l, blindRecipe: r)
                var bPx = [UInt16](repeating: 0, count: w * h * 4)
                var dPx = [UInt16](repeating: 0, count: w * h * 4)
                baseTex.getBytes(&bPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                blindTex.getBytes(&dPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                var sum: Float = 0
                var bright = 0, dark = 0
                for i in stride(from: 0, to: bPx.count, by: 4) {
                    let bL = 0.2126 * Float(Float16(bitPattern: bPx[i])) + 0.7152 * Float(Float16(bitPattern: bPx[i + 1])) + 0.0722 * Float(Float16(bitPattern: bPx[i + 2]))
                    let dL = 0.2126 * Float(Float16(bitPattern: dPx[i])) + 0.7152 * Float(Float16(bitPattern: dPx[i + 1])) + 0.0722 * Float(Float16(bitPattern: dPx[i + 2]))
                    let diff = dL - bL
                    sum += diff
                    if diff > 0.02 { bright += 1 }
                    else if diff < -0.02 { dark += 1 }
                }
                return (sum / Float(w * h), bright, dark)
            }
            let dfPortra = try signedDeltaStats(params: portraParams, lut: portraLUT, recipe: dustFiberRecipe)
            let dfHP5 = try signedDeltaStats(params: hp5Params, lut: hp5LUT, recipe: dustFiberRecipe)
            let dfVelvia = try signedDeltaStats(params: velviaParams, lut: velviaLUT, recipe: dustFiberRecipe)
            try check(dfPortra.brightPx > dfPortra.darkPx * 3 && dfHP5.brightPx > dfHP5.darkPx * 3,
                      "Negatives render dust & fibers predominantly bright (Portra \(dfPortra.brightPx):\(dfPortra.darkPx), HP5 \(dfHP5.brightPx):\(dfHP5.darkPx))")
            try check(dfVelvia.darkPx > dfVelvia.brightPx * 3,
                      "Slide (Velvia) renders dust & fibers predominantly dark (\(dfVelvia.darkPx):\(dfVelvia.brightPx))")

            var negScratchDark = 0, negScratchBright = 0
            var bwScratchDark = 0, bwScratchBright = 0
            var slideScratchDark = 0, slideScratchBright = 0
            for k in 0..<12 {
                let r = BlindDevelopRecipe(
                    editionNumber: k + 1,
                    seed: UInt32(0x31415927 &+ UInt32(k) &* 0x9E3779B9) | 1,
                    scratchCount: 3,
                    scratchIntensity: 0.80,
                    scratchHorizontal: true
                )
                let pSt = try signedDeltaStats(params: portraParams, lut: portraLUT, recipe: r)
                let bSt = try signedDeltaStats(params: hp5Params, lut: hp5LUT, recipe: r)
                let vSt = try signedDeltaStats(params: velviaParams, lut: velviaLUT, recipe: r)
                negScratchDark += pSt.darkPx; negScratchBright += pSt.brightPx
                bwScratchDark += bSt.darkPx; bwScratchBright += bSt.brightPx
                slideScratchDark += vSt.darkPx; slideScratchBright += vSt.brightPx
            }
            try check(negScratchDark > negScratchBright && bwScratchDark > bwScratchBright,
                      "Negatives render emulsion scratches predominantly dark (Portra \(negScratchDark):\(negScratchBright), HP5 \(bwScratchDark):\(bwScratchBright))")
            try check(slideScratchBright > slideScratchDark,
                      "Slide renders positive scratches predominantly bright (Velvia \(slideScratchBright):\(slideScratchDark))")

            // 8y-2. ECN-2 Edge Remjet Residue: strictly localized to outer margin (leaves frame center 100% untouched)
            let cineLUT = catalog.loadLUT(for: "kodakVision3_500T")
            var cineParams = EditParameters()
            cineParams.filmLUT.selectedPresetID = "kodakVision3_500T"
            let darkCineFrame = makeSolidTex(0.06, 0.06, 0.06)
            let remjetOnly = BlindDevelopRecipe(
                editionNumber: 1,
                seed: 0x52190001,
                remjetStrength: 0.42,
                remjetEdge: 2, // top edge
                remjetSpan: 0.45
            )
            let cineBaseTex = try engine.render(source: darkCineFrame, params: cineParams, lut: cineLUT)
            let cineRemjetTex = try engine.render(source: darkCineFrame, params: cineParams, lut: cineLUT, blindRecipe: remjetOnly)
            var cbPx = [UInt16](repeating: 0, count: w * h * 4)
            var crPx = [UInt16](repeating: 0, count: w * h * 4)
            cineBaseTex.getBytes(&cbPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            cineRemjetTex.getBytes(&crPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            var topEdgeMaxDiff: Float = 0
            var centerMaxDiff: Float = 0
            for y in 0..<h {
                for x in 0..<w {
                    let i = (y * w + x) * 4
                    let d = abs(Float(Float16(bitPattern: crPx[i])) - Float(Float16(bitPattern: cbPx[i])))
                    if y < 5 { topEdgeMaxDiff = max(topEdgeMaxDiff, d) }
                    if y >= h / 4 && y <= (3 * h) / 4 { centerMaxDiff = max(centerMaxDiff, d) }
                }
            }
            try check(topEdgeMaxDiff > 0.015 && topEdgeMaxDiff < 0.40,
                      "ECN-2 edge remjet residue must render subtly along chosen outer edge (maxDiff=\(topEdgeMaxDiff))")
            try check(centerMaxDiff < 1e-4,
                      "ECN-2 edge remjet residue must leave frame center completely untouched (centerDiff=\(centerMaxDiff))")

            // 8z. Film Pipeline Calibration Regressions:
            //     (1) Finite-white shoulder & luma-driven bright saturated color protection;
            //     (2) 69-stock 18% middle-gray exposure normalization (including Agfa APX 100 & Rollei Retro 80s);
            //     (3) Soft 2-tap dye-cloud chroma grain (anti-aliased Selwyn parity & softer acutance than silver luma);
            //     (4) Scanner base+fog shadow grain floor + perceptual-flat mode when crowdedEmulsions=false;
            //     (5) Linear-energy halation point-lamp vs broad-window differentiation;
            //     (6) Midtone-weighted uneven development protecting paper white.
            let pFiniteWhite = try sampleCenter(try engine.render(source: makeSolidTex(6.6, 6.6, 6.6), params: portraParams, lut: portraLUT))
            let pLumFinite = 0.2126 * pFiniteWhite.0 + 0.7152 * pFiniteWhite.1 + 0.0722 * pFiniteWhite.2
            try check(pLumFinite > 0.996, "Finite-white shoulder reaches paper white at HDR ceiling (\(pLumFinite))")

            let ektarLUT = try XCTUnwrapCompat(catalog.loadLUT(for: "ektar100"))
            var ektar100Params = EditParameters()
            ektar100Params.filmLUT.selectedPresetID = "ektar100"
            ektar100Params.filmLUT.intensity = 1.0
            let satYellowOut = try sampleCenter(try engine.render(source: makeSolidTex(0.95, 0.80, 0.05), params: ektar100Params, lut: ektarLUT))
            let satSkyOut = try sampleCenter(try engine.render(source: makeSolidTex(0.05, 0.35, 0.85), params: ektar100Params, lut: ektarLUT))
            try check(satYellowOut.0 > 0.75 && satYellowOut.1 > 0.74,
                      "Filmic H&D curve keeps bright saturated yellow luminous without dulling (\(satYellowOut))")
            try check(satSkyOut.2 > 0.80,
                      "Luma-driven shoulder preserves bright sky blue without maxRGB darkening (\(satSkyOut))")

            // 8aa. Saturated Sunset Highlight Ray Strict Monotonicity (prevents luminance-reversal halo rings)
            //      Sweep a saturated sunset-orange ray t * (1.0, 0.62, 0.18) across t = 0.70..2.20 on
            //      Original RAW, Color Negative (Portra 400), and Slide (Velvia 50) in a single GPU ramp texture.
            let rampW = 31
            let rampH = 4
            let rampDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: rampW, height: rampH, mipmapped: false)
            rampDesc.usage = [.shaderRead]
            let sunsetRampTex = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: rampDesc))
            var rampBytes = [UInt16](repeating: 0, count: rampW * rampH * 4)
            for ry in 0..<rampH {
                for rx in 0..<rampW {
                    let t = 0.70 + Float(rx) * 0.05 // 0.70 .. 2.20
                    let idx = (ry * rampW + rx) * 4
                    rampBytes[idx]     = Float16(t * 1.00).bitPattern
                    rampBytes[idx + 1] = Float16(t * 0.62).bitPattern
                    rampBytes[idx + 2] = Float16(t * 0.18).bitPattern
                    rampBytes[idx + 3] = oneF16
                }
            }
            sunsetRampTex.replace(region: MTLRegionMake2D(0, 0, rampW, rampH), mipmapLevel: 0, withBytes: rampBytes, bytesPerRow: rampW * 8)

            let sunsetCases: [(String, EditParameters, LUT3D?)] = [
                ("Original RAW", EditParameters(), nil),
                ("Portra 400", portraParams, portraLUT),
                ("Velvia 50", velviaParams, velviaLUT)
            ]
            for (label, sParams, sLUT) in sunsetCases {
                let rendered = try engine.render(source: sunsetRampTex, params: sParams, lut: sLUT)
                var outPx = [UInt16](repeating: 0, count: rampW * rampH * 4)
                rendered.getBytes(&outPx, bytesPerRow: rampW * 8, from: MTLRegionMake2D(0, 0, rampW, rampH), mipmapLevel: 0)
                let midRow = rampH / 2
                var prevLum: Float = -1
                var prevR: Float = -1
                for rx in 0..<rampW {
                    let idx = (midRow * rampW + rx) * 4
                    let r = Float(Float16(bitPattern: outPx[idx]))
                    let g = Float(Float16(bitPattern: outPx[idx + 1]))
                    let b = Float(Float16(bitPattern: outPx[idx + 2]))
                    let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    if rx > 0 {
                        let tVal = 0.70 + Float(rx) * 0.05
                        try check(lum >= prevLum - 1e-4,
                                  "\(label) sunset highlight ray must be strictly monotonic without reversal ring at t=\(tVal) (prev=\(prevLum), cur=\(lum))")
                        if label == "Original RAW" {
                            try check(r >= prevR - 1e-4,
                                      "Original RAW sunset red channel must be monotonic at t=\(tVal) (prev=\(prevR), cur=\(r))")
                        }
                    }
                    prevLum = lum
                    prevR = r
                }
            }

            // 8ab. Real-world varying-chroma sunset sky profile (measured from Nikon Z7 II _LXL0956.NEF):
            //      As the sky approaches the sun/horizon, R climbs past 1.0 while G/R drops (higher chroma).
            //      Per-channel D-logE must keep horizon brightness higher than the mid-sky without maxRGB halo dip!
            let skySamples: [(Float, Float, Float)] = [
                (0.769, 0.676, 0.556),
                (0.888, 0.762, 0.593),
                (1.018, 0.853, 0.620), // where maxRGB scaling created a false bright halo ring!
                (1.188, 0.959, 0.648),
                (1.386, 1.064, 0.654),
                (1.577, 1.138, 0.617)
            ]
            var prevSkyLum: Float = -1
            for (sIdx, (sr, sg, sb)) in skySamples.enumerated() {
                let sOut = try sampleCenter(try engine.render(source: makeSolidTex(sr, sg, sb), params: EditParameters(), lut: nil))
                let sLum = 0.2126 * sOut.0 + 0.7152 * sOut.1 + 0.0722 * sOut.2
                if sIdx > 0 {
                    try check(sLum >= prevSkyLum - 1e-3,
                              "Real sunset varying-chroma sky must increase monotonically toward sun without bright halo ring (step \(sIdx): \(prevSkyLum) -> \(sLum))")
                }
                prevSkyLum = sLum
            }

            for st in CuratedFilmCatalog.allStocks {
                var sp = EditParameters()
                sp.filmLUT.selectedPresetID = st.id
                let stLUT = catalog.loadLUT(for: st.id)
                let gOut = try sampleCenter(try engine.render(source: grayTex, params: sp, lut: stLUT))
                let gLum = 0.2126 * gOut.0 + 0.7152 * gOut.1 + 0.0722 * gOut.2
                let evShift = log2(max(srgbToLin(gLum), 1e-4) / 0.18)
                try check(abs(evShift) < 0.30,
                          "Stock \(st.id) middle-gray EV shift must stay normalized within +-0.30 EV (got \(evShift) EV, luma=\(gLum))")
                if st.id == "agfaAPX100" {
                    try check(abs(evShift) < 0.15, "Agfa APX 100 middle-gray normalized within +-0.15 EV (got \(evShift) EV)")
                }
                let wOut = try sampleCenter(try engine.render(source: paperWhiteTex, params: sp, lut: stLUT))
                let wLum = 0.2126 * wOut.0 + 0.7152 * wOut.1 + 0.0722 * wOut.2
                try check(wLum > 0.94, "Stock \(st.id) keeps paper white crisp > 0.94 (got \(wLum))")
            }

            // Dye-cloud chroma grain anti-aliasing & softness vs luma silver crystals
            var chromaGrainP = EditParameters()
            chromaGrainP.grain = FilmGrainSettings(profile: .medium400, intensity: 0.50, size: 1.15, roughness: 0.65, chromaAmount: 0.80)
            let cg4k = readPatch(try engine.render(source: bigGray, params: chromaGrainP, lut: nil, grainSeed: 4242), x: 1792, y: 1100, size: 512)
            let cg2k = readPatch(try engine.render(source: smallGray, params: chromaGrainP, lut: nil, grainSeed: 4242), x: 896, y: 550, size: 256)
            func chromaStats(_ px: [UInt16], side: Int) -> (stdRB: Float, relAcutRB: Float, relAcutY: Float) {
                let n = side * side
                var sumRB: Float = 0, sumY: Float = 0
                for i in 0..<n {
                    let r = Float(Float16(bitPattern: px[i * 4]))
                    let g = Float(Float16(bitPattern: px[i * 4 + 1]))
                    let b = Float(Float16(bitPattern: px[i * 4 + 2]))
                    sumRB += (r - b)
                    sumY += (0.2126 * r + 0.7152 * g + 0.0722 * b)
                }
                let meanRB = sumRB / Float(n)
                let meanY = sumY / Float(n)
                var varRB: Float = 0, varY: Float = 0, diffRB: Float = 0, diffY: Float = 0
                var dCount = 0
                for y in 0..<side {
                    for x in 0..<side {
                        let i = (y * side + x) * 4
                        let r = Float(Float16(bitPattern: px[i]))
                        let g = Float(Float16(bitPattern: px[i + 1]))
                        let b = Float(Float16(bitPattern: px[i + 2]))
                        let rb = r - b
                        let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                        varRB += (rb - meanRB) * (rb - meanRB)
                        varY += (lum - meanY) * (lum - meanY)
                        if x + 1 < side {
                            let j = i + 4
                            let r2 = Float(Float16(bitPattern: px[j]))
                            let g2 = Float(Float16(bitPattern: px[j + 1]))
                            let b2 = Float(Float16(bitPattern: px[j + 2]))
                            let drb = (r2 - b2) - rb
                            let dy = (0.2126 * r2 + 0.7152 * g2 + 0.0722 * b2) - lum
                            diffRB += drb * drb
                            diffY += dy * dy
                            dCount += 1
                        }
                    }
                }
                let sRB = sqrt(varRB / Float(n))
                let sY = sqrt(varY / Float(n))
                let aRB = sqrt(diffRB / Float(max(1, dCount))) / max(sRB, 1e-6)
                let aY = sqrt(diffY / Float(max(1, dCount))) / max(sY, 1e-6)
                return (sRB, aRB, aY)
            }
            var cg4kBox = [UInt16](repeating: 0, count: 256 * 256 * 4)
            for y in 0..<256 {
                for x in 0..<256 {
                    for ch in 0..<3 {
                        var acc: Float = 0
                        for dy in 0..<2 { for dx in 0..<2 {
                            acc += Float(Float16(bitPattern: cg4k[((y * 2 + dy) * 512 + x * 2 + dx) * 4 + ch]))
                        } }
                        cg4kBox[(y * 256 + x) * 4 + ch] = Float16(acc * 0.25).bitPattern
                    }
                    cg4kBox[(y * 256 + x) * 4 + 3] = oneF16
                }
            }
            let cs4k = chromaStats(cg4k, side: 512)
            let cs2k = chromaStats(cg2k, side: 256)
            let csBox = chromaStats(cg4kBox, side: 256)
            let chromaSelwynRatio = cs2k.stdRB / max(csBox.stdRB, 1e-6)
            try check(chromaSelwynRatio > 0.78 && chromaSelwynRatio < 1.25,
                      "2-tap dye-cloud chroma grain matches 4096->2048 downsampled chroma std without aliasing (ratio=\(chromaSelwynRatio))")
            try check(cs4k.relAcutRB < cs4k.relAcutY * 0.72,
                      "Dye-cloud chroma grain is spatially softer than silver-crystal luma grain (chromaAcut=\(cs4k.relAcutRB) vs lumaAcut=\(cs4k.relAcutY))")

            // Shadow base+fog grain floor (default) & scanner-flat mode (enableCrowdedEmulsions = false)
            let stdPureBlack = try grainStd(atLinear: 0.0)
            try check(stdShadow > 0.006 && stdPureBlack < 0.0005,
                      "Dark shadows retain perceptible film-scan grain (\(stdShadow)) while pure black stays clean (\(stdPureBlack))")
            let flatPhysics = GrainPhysicsOptions(enableMultiLayerNPS: true, enableCrowdedEmulsions: false, enableEmulsionMTF: true, enableExposureCoupling: true)
            let flatShadow = try patchStats(readPatch(try engine.render(source: makeGrainFrame(0.02, width: 4096, height: 512), params: grainParams, lut: nil, grainPhysics: flatPhysics), x: 1792, y: 0, size: 512), nanLabel: "Flat shadow NaN").stdR
            let flatMid = try patchStats(readPatch(try engine.render(source: makeGrainFrame(0.18, width: 4096, height: 512), params: grainParams, lut: nil, grainPhysics: flatPhysics), x: 1792, y: 0, size: 512), nanLabel: "Flat mid NaN").stdR
            try check(flatShadow > flatMid * 0.80 && flatShadow < flatMid * 1.20,
                      "Scanner-flat grain mode keeps uniform perceptual sigma across shadows & midtones (\(flatShadow) vs \(flatMid))")

            // Linear-energy halation: compact 12x point lamp radiates distinctly stronger halo than wide 3x window
            let hw = 512, hh = 256
            let hDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: hw, height: hh, mipmapped: false)
            hDesc.usage = [.shaderRead]
            let hScene = try XCTUnwrapCompat(engine.device.makeTexture(descriptor: hDesc))
            var hBytes = [UInt16](repeating: 0, count: hw * hh * 4)
            let bgH16 = Float16(0.03).bitPattern
            let lampH16 = Float16(12.0).bitPattern
            let winH16 = Float16(3.0).bitPattern
            for y in 0..<hh {
                for x in 0..<hw {
                    let dx = x - 110, dy = y - 128
                    let v: UInt16
                    if dx * dx + dy * dy <= 25 {
                        v = lampH16 // compact r=5px 12x lamp
                    } else if x >= 300 && x <= 400 && y >= 78 && y <= 178 {
                        v = winH16  // broad 100x100px 3x window
                    } else {
                        v = bgH16
                    }
                    let i = (y * hw + x) * 4
                    hBytes[i] = v; hBytes[i + 1] = v; hBytes[i + 2] = v; hBytes[i + 3] = oneF16
                }
            }
            hBytes.withUnsafeBytes { ptr in
                hScene.replace(region: MTLRegionMake2D(0, 0, hw, hh), mipmapLevel: 0, withBytes: ptr.baseAddress!, bytesPerRow: hw * 8)
            }
            var hTestP = EditParameters()
            hTestP.halation = HalationSettings(mode: .halation, intensity: 0.55, threshold: 0.80, radius: 1.5)
            let hOutTex = try engine.render(source: hScene, params: hTestP, lut: nil)
            var hOutRow = [UInt16](repeating: 0, count: hw * 4)
            hOutTex.getBytes(&hOutRow, bytesPerRow: hw * 8, from: MTLRegionMake2D(0, 128, hw, 1), mipmapLevel: 0)
            let hBgR = Float(Float16(bitPattern: hOutRow[8 * 4]))
            let lampHaloDeltaR = Float(Float16(bitPattern: hOutRow[(110 + 11) * 4])) - hBgR
            let winHaloDeltaR = Float(Float16(bitPattern: hOutRow[(400 + 6) * 4])) - hBgR
            try check(lampHaloDeltaR > winHaloDeltaR * 1.40,
                      "Linear-energy halation gives 12x compact lamp distinctly stronger halo than 3x window (lamp=\(lampHaloDeltaR) vs win=\(winHaloDeltaR))")

            // Midtone-weighted uneven development protects paper white while modulating midtones
            for uStyle in 0...2 {
                let uRecipe = BlindDevelopRecipe(
                    editionNumber: 1,
                    seed: 0x13579BDF,
                    unevenStyle: uStyle,
                    unevenStrength: 0.16,
                    unevenFreq: 2.6,
                    unevenAngle: 0.8
                )
                let wBase = try sampleCenter(try engine.render(source: paperWhiteTex, params: EditParameters(), lut: nil)).0
                let wUneven = try engine.render(source: paperWhiteTex, params: EditParameters(), lut: nil, blindRecipe: uRecipe)
                var wuPx = [UInt16](repeating: 0, count: w * h * 4)
                wUneven.getBytes(&wuPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                var minWhite: Float = 2.0
                for i in stride(from: 0, to: wuPx.count, by: 4) {
                    minWhite = min(minWhite, Float(Float16(bitPattern: wuPx[i])))
                }
                try check(minWhite > wBase - 0.015,
                          "Uneven development style \(uStyle) protects paper white from greying (base=\(wBase), min=\(minWhite))")

                let gUneven = try engine.render(source: grayTex, params: EditParameters(), lut: nil, blindRecipe: uRecipe)
                var guPx = [UInt16](repeating: 0, count: w * h * 4)
                gUneven.getBytes(&guPx, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                var minG: Float = 2.0, maxG: Float = -1.0
                for i in stride(from: 0, to: guPx.count, by: 4) {
                    let v = Float(Float16(bitPattern: guPx[i]))
                    minG = min(minG, v); maxG = max(maxG, v)
                }
                try check(maxG - minG > 0.035,
                          "Uneven development style \(uStyle) retains organic midtone modulation (span=\(maxG - minG))")
            }

            print("[PASS] 8. GPU Color Pipeline (Shadows, Temp/Tint, Contrast, Split Toning, Fade, Vignette, Optics, Latitude, 69-Stock Calibration, Dye-Cloud Grain, Linear Halation, Process Polarity, Grain std=\(String(format: "%.3f", stdR)))")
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
            try check(CuratedFilmCatalog.allStocks.count == 69, "CuratedFilmCatalog has 69 stocks")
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
            try check(hist.luma.count == 128 && (hist.luma.max() ?? 0) > 0.5, "Histogram computed cleanly")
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
