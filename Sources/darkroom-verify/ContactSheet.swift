import Foundation
import CoreGraphics
import CoreImage
import CoreText
import ImageIO
import Metal
import UniformTypeIdentifiers
import DarkroomCore

/// On-demand visual contact-sheet generator for human visual QA of analog effects
/// (light leaks, roll continuity, micro fibers, dust, uneven bath, scratches, film grain, or combined blind print).
/// Not invoked during default `swift run darkroom-verify` CI/test runs.
enum ContactSheetRunner {
    enum Mode: String, CaseIterable {
        case leak, roll, fiber, dust, uneven, scratch, ecn2, grain, all
    }

    struct Options {
        var rawPath = ""
        var mode: Mode = .leak
        var stockID: String? = nil
        var outPath = "contact-sheet.jpg"
        var count = 24
        var tile = 640
        var cols: Int? = nil
        var loupe = false
        var baseSeed: UInt32 = 0xC0FFEE
        var catalogPath = CatalogStore.defaultStoreURL.path
    }

    static func runIfRequested(args: [String]) throws -> Bool {
        guard args.contains("--contact-sheet") else { return false }

        var o = Options()
        var i = 0
        while i < args.count {
            let a = args[i]
            switch a {
            case "--contact-sheet":
                if i + 1 < args.count { o.rawPath = args[i + 1]; i += 1 }
            case "--mode":
                if i + 1 < args.count, let m = Mode(rawValue: args[i + 1].lowercased()) {
                    o.mode = m; i += 1
                }
            case "--stock":
                if i + 1 < args.count { o.stockID = args[i + 1]; i += 1 }
            case "--out":
                if i + 1 < args.count { o.outPath = args[i + 1]; i += 1 }
            case "--count":
                if i + 1 < args.count { o.count = max(1, Int(args[i + 1]) ?? 24); i += 1 }
            case "--tile":
                if i + 1 < args.count { o.tile = max(128, Int(args[i + 1]) ?? 640); i += 1 }
            case "--cols":
                if i + 1 < args.count { o.cols = max(1, Int(args[i + 1]) ?? 4); i += 1 }
            case "--loupe":
                o.loupe = true
            case "--base-seed":
                if i + 1 < args.count { o.baseSeed = UInt32(args[i + 1]) ?? o.baseSeed; i += 1 }
            case "--catalog":
                if i + 1 < args.count { o.catalogPath = args[i + 1]; i += 1 }
            default:
                break
            }
            i += 1
        }

        guard !o.rawPath.isEmpty else {
            let modes = Mode.allCases.map(\.rawValue).joined(separator: "|")
            print("Usage: darkroom-verify --contact-sheet <raw> [--mode \(modes)] [--out sheet.jpg] [--count 24] [--tile 640] [--base-seed N]")
            exit(2)
        }

        let rawURL = URL(fileURLWithPath: o.rawPath).standardizedFileURL
        let catalog = CatalogStore(storeURL: URL(fileURLWithPath: o.catalogPath))
        var baseParams = catalog.record(for: rawURL).edits
        if let sid = o.stockID {
            baseParams.filmLUT.selectedPresetID = sid
        } else if o.mode == .ecn2, baseParams.filmLUT.selectedPresetID == nil {
            baseParams.filmLUT.selectedPresetID = "kodakVision3_500T"
        }
        let lut = CuratedFilmCatalog().loadLUT(for: baseParams.filmLUT.selectedPresetID)
        print("[contact-sheet] mode=\(o.mode.rawValue) stock=\(baseParams.filmLUT.selectedPresetID ?? "none") lut=\(lut?.title ?? "-")")

        let renderEdge = o.loupe ? max(o.tile, 2200) : o.tile
        let engine = try RenderEngine()
        let meta = try RAWLoader().loadMetadata(from: rawURL)
        let reqEdge = RenderEngine.requiredSourceLongEdge(
            sourceWidth: meta.width,
            sourceHeight: meta.height,
            geometry: baseParams.geometry,
            targetMaxLongEdge: renderEdge
        )
        let decodeEdge = reqEdge.map { Int((Double($0) * 1.05).rounded(.up)) }
        let source = try RAWLoader().decodeToLinearTexture(
            url: rawURL,
            maxLongEdge: decodeEdge,
            device: engine.device,
            ciContext: engine.ciContext
        )
        let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let ciCtx = engine.ciContext

        var cleanRGBA: [UInt8]? = nil
        if o.loupe {
            let cleanTex = try engine.render(
                source: source,
                params: baseParams,
                lut: lut,
                targetMaxLongEdge: renderEdge,
                blindRecipe: nil
            )
            let cleanCG = try textureToCGImage(cleanTex, context: ciCtx, colorSpace: srgbSpace)
            cleanRGBA = rgbaBytes(of: cleanCG, space: srgbSpace)
        }

        var tiles: [(CGImage, String)] = []
        let rollID = UUID(uuidString: "B2F25B90-5959-4E58-9863-8419E91AEDD6")!
        let itemCount = (o.mode == .grain) ? min(o.count, 12) : o.count

        for idx in 0..<itemCount {
            let seed = mixSeed(base: o.baseSeed, index: idx)
            let (params, recipe, label) = makeVariation(
                mode: o.mode,
                baseParams: baseParams,
                seed: seed,
                index: idx,
                rollID: rollID
            )
            let tex = try engine.render(
                source: source,
                params: params,
                lut: lut,
                targetMaxLongEdge: renderEdge,
                blindRecipe: recipe
            )
            let cg = try textureToCGImage(tex, context: ciCtx, colorSpace: srgbSpace)
            if o.loupe, let refBuf = cleanRGBA {
                let cropped = loupeCrop(cg, cleanRGBA: refBuf, space: srgbSpace, cropW: 560, cropH: 400)
                tiles.append((cropped, "\(label) [1:1 Loupe]"))
            } else {
                tiles.append((cg, label))
            }
        }

        let cols = o.cols ?? (o.loupe ? 3 : ((o.mode == .grain) ? 4 : 6))
        let rows = (tiles.count + cols - 1) / cols
        let tw = tiles[0].0.width
        let th = tiles[0].0.height
        let gap = 14
        let labelH = 26
        let width = cols * tw + (cols + 1) * gap
        let height = rows * (th + labelH) + (rows + 1) * gap

        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: srgbSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw NSError(domain: "ContactSheet", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create CGContext"])
        }
        ctx.setFillColor(CGColor(gray: 0.08, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        for (idx, tile) in tiles.enumerated() {
            let c = idx % cols
            let r = idx / cols
            let x = gap + c * (tw + gap)
            let yTop = gap + r * (th + labelH + gap)
            let y = height - yTop - th
            ctx.draw(tile.0, in: CGRect(x: x, y: y, width: tile.0.width, height: tile.0.height))
            drawLabel(tile.1, in: ctx, at: CGPoint(x: x + 2, y: y - 19), size: 14)
        }

        let outURL = URL(fileURLWithPath: o.outPath)
        guard let img = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "ContactSheet", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to write JPEG"])
        }
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: 0.90] as CFDictionary)
        CGImageDestinationFinalize(dest)
        print("[contact-sheet] wrote \(outURL.path) (\(width)x\(height), \(tiles.count) tiles)")
        return true
    }

    private static func mixSeed(base: UInt32, index: Int) -> UInt32 {
        var z = UInt64(base) &+ UInt64(index + 1) &* 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return UInt32(truncatingIfNeeded: z ^ (z >> 31)) | 1
    }

    private static func randFloat(_ seed: UInt32, salt: UInt64, _ lo: Float, _ hi: Float) -> Float {
        var z = UInt64(seed) &+ salt &* 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        let u = Float((z ^ (z >> 31)) >> 40) / Float(1 << 24)
        return lo + u * (hi - lo)
    }

    private static func makeVariation(
        mode: Mode,
        baseParams: EditParameters,
        seed: UInt32,
        index: Int,
        rollID: UUID
    ) -> (EditParameters, BlindDevelopRecipe?, String) {
        var params = baseParams
        switch mode {
        case .leak:
            let leak = LightLeakEngine.generate(seed: seed, probability: 1.0)
            let recipe = BlindDevelopRecipe.leakOnly(editionNumber: index + 1, seed: seed, lightLeak: leak)
            return (params, recipe, String(format: "#%02d %08X %@", index + 1, seed, leak.exifLabel ?? "-"))

        case .roll:
            let ctx = LightLeakRollContext(rollID: rollID, frameIndex: index)
            let leak = LightLeakEngine.generate(seed: seed, probability: 1.0, roll: ctx)
            let recipe = BlindDevelopRecipe.leakOnly(editionNumber: index + 1, seed: seed, lightLeak: leak)
            return (params, recipe, String(format: "F%02d %08X %@", index + 1, seed, leak.exifLabel ?? "-"))

        case .fiber:
            let count = 1 + (index % 4)
            let lenScale = randFloat(seed, salt: 1, 0.8, 2.2)
            let opacity = randFloat(seed, salt: 2, 0.55, 0.85)
            let recipe = BlindDevelopRecipe(editionNumber: index + 1, seed: seed, fiberCount: count, fiberLengthScale: lenScale, fiberOpacity: opacity)
            return (params, recipe, String(format: "#%02d Fiber x%d len=%.1f op=%.2f", index + 1, count, lenScale, opacity))

        case .dust:
            let count = 2 + (index % 6)
            let scale = randFloat(seed, salt: 3, 0.75, 1.35)
            let opacity = randFloat(seed, salt: 4, 0.50, 0.82)
            let bright = randFloat(seed, salt: 5, 0.15, 0.90)
            let recipe = BlindDevelopRecipe(editionNumber: index + 1, seed: seed, dustCount: count, dustScale: scale, dustOpacity: opacity, dustBrightRatio: bright)
            return (params, recipe, String(format: "#%02d Dust x%d sc=%.2f br=%.2f", index + 1, count, scale, bright))

        case .uneven:
            let style = index % 3
            let strength = randFloat(seed, salt: 6, 0.06, 0.22)
            let freq = randFloat(seed, salt: 7, 1.4, 3.8)
            let angle = randFloat(seed, salt: 8, 0, Float.pi * 2)
            let styleNames = ["Mottled", "Directional", "OffCenter"]
            let recipe = BlindDevelopRecipe(editionNumber: index + 1, seed: seed, unevenStyle: style, unevenStrength: strength, unevenFreq: freq, unevenAngle: angle)
            return (params, recipe, String(format: "#%02d %@ str=%.2f", index + 1, styleNames[style], strength))

        case .scratch:
            let count = 1 + (index % 3)
            let intensity = randFloat(seed, salt: 9, 0.45, 0.86)
            let horiz = (index % 4 != 3)
            let recipe = BlindDevelopRecipe(editionNumber: index + 1, seed: seed, scratchCount: count, scratchIntensity: intensity, scratchHorizontal: horiz)
            return (params, recipe, String(format: "#%02d Scratch x%d int=%.2f", index + 1, count, intensity))

        case .ecn2:
            // Showcase ECN-2 cinema flavor: edge remjet residue, cinema gate scratches, and subtle combinations
            let sub = index % 3
            if sub == 0 {
                // Edge remjet residue only
                let strength = randFloat(seed, salt: 11, 0.26, 0.48)
                let edges = [2, 3, 0, 1]
                let edge = edges[(index / 3) % edges.count]
                let span = randFloat(seed, salt: 12, 0.26, 0.48)
                let edgeNames = ["Left", "Right", "Top", "Bottom"]
                let recipe = BlindDevelopRecipe(
                    editionNumber: index + 1,
                    seed: seed,
                    remjetStrength: strength,
                    remjetEdge: edge,
                    remjetSpan: span
                )
                return (params, recipe, String(format: "#%02d Remjet(%@) str=%.2f", index + 1, edgeNames[edge], strength))
            } else if sub == 1 {
                // Cinema gate transport scratch only
                let count = 1 + ((index / 3) % 2)
                let intensity = randFloat(seed, salt: 13, 0.36, 0.72)
                let recipe = BlindDevelopRecipe(
                    editionNumber: index + 1,
                    seed: seed,
                    scratchCount: count,
                    scratchIntensity: intensity,
                    scratchHorizontal: true,
                    isCinemaGateScratch: true
                )
                return (params, recipe, String(format: "#%02d GateScratch x%d int=%.2f", index + 1, count, intensity))
            } else {
                // Combined restrained ECN-2 remjet + gate scratch
                let strength = randFloat(seed, salt: 14, 0.24, 0.44)
                let edge = ((index / 3) % 2 == 0) ? 2 : 3
                let span = randFloat(seed, salt: 15, 0.24, 0.46)
                let intensity = randFloat(seed, salt: 16, 0.34, 0.64)
                let recipe = BlindDevelopRecipe(
                    editionNumber: index + 1,
                    seed: seed,
                    scratchCount: 1,
                    scratchIntensity: intensity,
                    scratchHorizontal: true,
                    isCinemaGateScratch: true,
                    remjetStrength: strength,
                    remjetEdge: edge,
                    remjetSpan: span
                )
                return (params, recipe, String(format: "#%02d ECN-2 Remjet+Gate", index + 1))
            }

        case .grain:
            let presets: [(String, GrainProfile, Float)] = [
                ("None", .none, 0.0),
                ("T-Grain 100 (0.35)", .fine100, 0.35),
                ("T-Grain 100 (0.65)", .fine100, 0.65),
                ("T-Grain 100 (0.95)", .fine100, 0.95),
                ("Classic 400 (0.35)", .medium400, 0.35),
                ("Classic 400 (0.65)", .medium400, 0.65),
                ("Classic 400 (0.95)", .medium400, 0.95),
                ("Cubic 800 (0.45)", .coarse800, 0.45),
                ("Cubic 800 (0.75)", .coarse800, 0.75),
                ("Cubic 800 (1.00)", .coarse800, 1.00),
                ("Silver Mono (0.55)", .silverMono, 0.55),
                ("Silver Mono (0.95)", .silverMono, 0.95)
            ]
            let p = presets[index % presets.count]
            var g = p.1.defaultSettings
            g.intensity = p.2
            params.grain = g
            return (params, nil, String(format: "#%02d %@", index + 1, p.0))

        case .all:
            let ctx = LightLeakRollContext(rollID: rollID, frameIndex: index)
            let recipe = BlindDevelopRecipe.generate(editionNumber: index + 1, seed: seed, roll: ctx)
            return (params, recipe, String(format: "#%02d %@", index + 1, recipe.exifNotes))
        }
    }

    private static func textureToCGImage(_ tex: MTLTexture, context: CIContext, colorSpace: CGColorSpace) throws -> CGImage {
        let extSRGB = CGColorSpace(name: CGColorSpace.extendedSRGB) ?? colorSpace
        guard var ci = CIImage(mtlTexture: tex, options: [.colorSpace: extSRGB]) else {
            throw NSError(domain: "ContactSheet", code: 3)
        }
        let w = CGFloat(tex.width)
        let h = CGFloat(tex.height)
        ci = ci.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -h))
        guard let cg = context.createCGImage(ci, from: CGRect(x: 0, y: 0, width: w, height: h), format: .RGBA8, colorSpace: colorSpace) else {
            throw NSError(domain: "ContactSheet", code: 4)
        }
        return cg
    }

    private static func rgbaBytes(of cg: CGImage, space: CGColorSpace) -> [UInt8] {
        let w = cg.width
        let h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        if let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return buf
    }

    private static func loupeCrop(
        _ cg: CGImage,
        cleanRGBA: [UInt8],
        space: CGColorSpace,
        cropW: Int,
        cropH: Int
    ) -> CGImage {
        let w = cg.width
        let h = cg.height
        let cw = min(cropW, w)
        let ch = min(cropH, h)
        let cur = rgbaBytes(of: cg, space: space)
        guard cur.count == cleanRGBA.count else {
            return cg.cropping(to: CGRect(x: (w - cw) / 2, y: (h - ch) / 2, width: cw, height: ch)) ?? cg
        }

        // Coarse cell energy map (16x16 px cells) to locate the richest scratch region
        let cell = 16
        let gw = (w + cell - 1) / cell
        let gh = (h + cell - 1) / cell
        var grid = [Int](repeating: 0, count: gw * gh)
        for y in stride(from: 0, to: h, by: 2) {
            let gy = y / cell
            let rowOff = y * w * 4
            for x in stride(from: 0, to: w, by: 2) {
                let i = rowOff + x * 4
                let dr = abs(Int(cur[i]) - Int(cleanRGBA[i]))
                let dg = abs(Int(cur[i + 1]) - Int(cleanRGBA[i + 1]))
                let db = abs(Int(cur[i + 2]) - Int(cleanRGBA[i + 2]))
                let d = dr + dg + db
                if d > 8 {
                    grid[gy * gw + (x / cell)] += d
                }
            }
        }

        let boxGW = max(1, cw / cell)
        let boxGH = max(1, ch / cell)
        var bestScore = -1
        var bestGX = max(0, (gw - boxGW) / 2)
        var bestGY = max(0, (gh - boxGH) / 2)
        if gw >= boxGW && gh >= boxGH {
            for gy in 0...(gh - boxGH) {
                for gx in 0...(gw - boxGW) {
                    var s = 0
                    for dy in 0..<boxGH {
                        let rOff = (gy + dy) * gw + gx
                        for dx in 0..<boxGW {
                            s += grid[rOff + dx]
                        }
                    }
                    if s > bestScore {
                        bestScore = s
                        bestGX = gx
                        bestGY = gy
                    }
                }
            }
        }

        let px = min(max(0, bestGX * cell), w - cw)
        let py = min(max(0, bestGY * cell), h - ch)
        return cg.cropping(to: CGRect(x: px, y: py, width: cw, height: ch)) ?? cg
    }

    private static func drawLabel(_ text: String, in ctx: CGContext, at point: CGPoint, size: CGFloat) {
        let font = CTFontCreateWithName("Menlo" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0.85, alpha: 1)
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        ctx.textPosition = point
        CTLineDraw(line, ctx)
    }
}
