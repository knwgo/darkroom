import Foundation
import CoreGraphics
import ImageIO
import simd

public struct LUT3D: Sendable {
    public let cacheID: UUID
    public let title: String
    public let size: Int
    public let domainMin: SIMD3<Float>
    public let domainMax: SIMD3<Float>
    /// Stored in R-fastest, G-middle, B-slowest order (`index = r + g * size + b * size * size`),
    /// matching Metal `MTLTextureType.type3D` `(x=R, y=G, z=B)`.
    public let data: [SIMD4<Float>]

    public init(
        cacheID: UUID = UUID(),
        title: String,
        size: Int,
        domainMin: SIMD3<Float> = SIMD3<Float>(0, 0, 0),
        domainMax: SIMD3<Float> = SIMD3<Float>(1, 1, 1),
        data: [SIMD4<Float>]
    ) {
        self.cacheID = cacheID
        self.title = title
        self.size = size
        self.domainMin = domainMin
        self.domainMax = domainMax
        self.data = data
    }
}

public enum LUTParserError: LocalizedError {
    case unsupportedExtension(String)
    case invalidFormat(String)
    case fileReadFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .unsupportedExtension(let ext):
            return "Unsupported LUT format '.\(ext)'. Supported formats: .cube, .3dl, and HaldCLUT .png."
        case .invalidFormat(let reason):
            return "Invalid LUT file: \(reason)"
        case .fileReadFailed(let url):
            return "Could not read LUT file: \(url.lastPathComponent)"
        }
    }
}

public enum LUTParser {
    public static func parse(url: URL) throws -> LUT3D {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "cube":
            guard let content = try? String(contentsOf: url, encoding: .utf8) else {
                throw LUTParserError.fileReadFailed(url)
            }
            return try parseCube(content, defaultTitle: url.deletingPathExtension().lastPathComponent)
        case "3dl":
            guard let content = try? String(contentsOf: url, encoding: .utf8) else {
                throw LUTParserError.fileReadFailed(url)
            }
            return try parse3DL(content, defaultTitle: url.deletingPathExtension().lastPathComponent)
        case "png", "tif", "tiff":
            return try parseHaldCLUT(url: url)
        default:
            throw LUTParserError.unsupportedExtension(ext)
        }
    }

    // MARK: - .cube Parser

    public static func parseCube(_ content: String, defaultTitle: String = "Custom LUT") throws -> LUT3D {
        var title = defaultTitle
        var size3D: Int?
        var size1D: Int?
        var domainMin = SIMD3<Float>(0, 0, 0)
        var domainMax = SIMD3<Float>(1, 1, 1)
        var entries: [SIMD4<Float>] = []

        let lines = content.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }

            // Strip inline comments
            let cleanLine: String
            if let hashIdx = line.firstIndex(of: "#") {
                cleanLine = String(line[..<hashIdx]).trimmingCharacters(in: .whitespaces)
            } else {
                cleanLine = line
            }
            if cleanLine.isEmpty { continue }

            let parts = cleanLine.split(whereSeparator: { $0.isWhitespace })
            guard let first = parts.first else { continue }

            switch first.uppercased() {
            case "TITLE":
                let rest = cleanLine.dropFirst(5).trimmingCharacters(in: .whitespaces)
                title = rest.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            case "LUT_3D_SIZE":
                if parts.count >= 2, let n = Int(parts[1]) {
                    size3D = n
                }
            case "LUT_1D_SIZE":
                if parts.count >= 2, let n = Int(parts[1]) {
                    size1D = n
                }
            case "DOMAIN_MIN":
                if parts.count >= 4,
                   let r = Float(parts[1]), let g = Float(parts[2]), let b = Float(parts[3]) {
                    domainMin = SIMD3<Float>(r, g, b)
                }
            case "DOMAIN_MAX":
                if parts.count >= 4,
                   let r = Float(parts[1]), let g = Float(parts[2]), let b = Float(parts[3]) {
                    domainMax = SIMD3<Float>(r, g, b)
                }
            case "LUT_3D_INPUT_RANGE", "LUT_1D_INPUT_RANGE":
                if parts.count >= 3, let mn = Float(parts[1]), let mx = Float(parts[2]) {
                    domainMin = SIMD3<Float>(repeating: mn)
                    domainMax = SIMD3<Float>(repeating: mx)
                }
            default:
                if parts.count >= 3,
                   let r = Float(parts[0]), let g = Float(parts[1]), let b = Float(parts[2]) {
                    entries.append(SIMD4<Float>(r, g, b, 1.0))
                }
            }
        }

        if let n = size3D {
            let expected = n * n * n
            guard n >= 2, entries.count == expected else {
                throw LUTParserError.invalidFormat("Expected \(expected) 3D LUT entries for size \(n), found \(entries.count).")
            }
            return LUT3D(title: title, size: n, domainMin: domainMin, domainMax: domainMax, data: entries)
        }

        if let n1d = size1D {
            guard n1d >= 2, entries.count == n1d else {
                throw LUTParserError.invalidFormat("Expected \(n1d) 1D LUT entries, found \(entries.count).")
            }
            // Convert 1D LUT to a 33^3 3D LUT cleanly
            let n3d = 33
            var data3D = [SIMD4<Float>]()
            data3D.reserveCapacity(n3d * n3d * n3d)
            for b in 0..<n3d {
                let tb = Float(b) / Float(n3d - 1)
                let outB = sample1D(entries, channel: 2, t: tb)
                for g in 0..<n3d {
                    let tg = Float(g) / Float(n3d - 1)
                    let outG = sample1D(entries, channel: 1, t: tg)
                    for r in 0..<n3d {
                        let tr = Float(r) / Float(n3d - 1)
                        let outR = sample1D(entries, channel: 0, t: tr)
                        data3D.append(SIMD4<Float>(outR, outG, outB, 1.0))
                    }
                }
            }
            return LUT3D(title: title, size: n3d, domainMin: domainMin, domainMax: domainMax, data: data3D)
        }

        // Infer cube size if header omitted
        let inferred = Int(round(cbrt(Double(entries.count))))
        if inferred >= 2 && inferred * inferred * inferred == entries.count {
            return LUT3D(title: title, size: inferred, domainMin: domainMin, domainMax: domainMax, data: entries)
        }

        throw LUTParserError.invalidFormat("Missing LUT_3D_SIZE or invalid entry count (\(entries.count)).")
    }

    private static func sample1D(_ entries: [SIMD4<Float>], channel: Int, t: Float) -> Float {
        let clamped = max(0, min(1, t))
        let pos = clamped * Float(entries.count - 1)
        let idx0 = Int(floor(pos))
        let idx1 = min(entries.count - 1, idx0 + 1)
        let frac = pos - Float(idx0)
        let v0 = entries[idx0][channel]
        let v1 = entries[idx1][channel]
        return v0 + frac * (v1 - v0)
    }

    // MARK: - .3dl Parser

    public static func parse3DL(_ content: String, defaultTitle: String = "3DL LUT") throws -> LUT3D {
        var triplets: [(Int, Int, Int)] = []
        var maxObserved = 0
        var passedShaperLine = false

        let lines = content.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }

            let parts = line.split(whereSeparator: { $0.isWhitespace })
            let ints = parts.compactMap { Int($0) }
            guard ints.count == parts.count else { continue }

            // First integer line with != 3 numbers (or >3 numbers) is the shaper mesh header
            if !passedShaperLine && ints.count > 3 {
                passedShaperLine = true
                continue
            }

            if ints.count == 3 {
                passedShaperLine = true
                let r = ints[0], g = ints[1], b = ints[2]
                maxObserved = max(maxObserved, r, g, b)
                triplets.append((r, g, b))
            }
        }

        let size = Int(round(cbrt(Double(triplets.count))))
        guard size >= 2, size * size * size == triplets.count else {
            throw LUTParserError.invalidFormat("3DL entry count (\(triplets.count)) is not a perfect cube.")
        }

        let denom: Float
        if maxObserved <= 1023 {
            denom = 1023.0
        } else if maxObserved <= 4095 {
            denom = 4095.0
        } else {
            denom = 65535.0
        }

        // .3dl stores B-fastest, G-middle, R-slowest. Reorder to R-fastest, G-middle, B-slowest.
        var data = [SIMD4<Float>](repeating: SIMD4<Float>(0, 0, 0, 1), count: triplets.count)
        var idx = 0
        for r in 0..<size {
            for g in 0..<size {
                for b in 0..<size {
                    let (vr, vg, vb) = triplets[idx]
                    idx += 1
                    let dst = r + g * size + b * size * size
                    data[dst] = SIMD4<Float>(
                        Float(vr) / denom,
                        Float(vg) / denom,
                        Float(vb) / denom,
                        1.0
                    )
                }
            }
        }

        return LUT3D(title: defaultTitle, size: size, data: data)
    }

    // MARK: - HaldCLUT .png / .tif Parser

    public static func parseHaldCLUT(url: URL, maxCubeSize: Int = 48) throws -> LUT3D {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw LUTParserError.fileReadFailed(url)
        }

        let width = cgImage.width
        let height = cgImage.height
        guard width == height, width >= 8 else {
            throw LUTParserError.invalidFormat("HaldCLUT image must be square.")
        }

        // width = level^3, cubeSize = level^2
        let level = Int(round(pow(Double(width), 1.0 / 3.0)))
        guard level * level * level == width else {
            throw LUTParserError.invalidFormat("HaldCLUT width \(width) is not a valid cube (level^3).")
        }
        let cubeSize = level * level

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &rgba,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw LUTParserError.invalidFormat("Failed to read HaldCLUT pixel buffer.")
        }

        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let title = url.deletingPathExtension().lastPathComponent
        let totalEntries = cubeSize * cubeSize * cubeSize

        if cubeSize <= maxCubeSize {
            var data = [SIMD4<Float>]()
            data.reserveCapacity(totalEntries)
            for i in 0..<totalEntries {
                let base = i * 4
                let r = Float(rgba[base]) / 255.0
                let g = Float(rgba[base + 1]) / 255.0
                let b = Float(rgba[base + 2]) / 255.0
                data.append(SIMD4<Float>(r, g, b, 1.0))
            }
            return LUT3D(title: title, size: cubeSize, data: data)
        }

        // Downsample large HaldCLUT (e.g. Level 12 144^3 -> 48^3) via trilinear sampling
        let targetSize = max(2, maxCubeSize)
        var data = [SIMD4<Float>]()
        data.reserveCapacity(targetSize * targetSize * targetSize)

        let srcMax = Float(cubeSize - 1)
        let dstMax = Float(targetSize - 1)

        @inline(__always)
        func sampleSrc(_ r: Int, _ g: Int, _ b: Int) -> SIMD3<Float> {
            let idx = (r + g * cubeSize + b * cubeSize * cubeSize) * 4
            return SIMD3<Float>(
                Float(rgba[idx]) / 255.0,
                Float(rgba[idx + 1]) / 255.0,
                Float(rgba[idx + 2]) / 255.0
            )
        }

        for bz in 0..<targetSize {
            let fb = (Float(bz) / dstMax) * srcMax
            let b0 = min(cubeSize - 1, Int(fb))
            let b1 = min(cubeSize - 1, b0 + 1)
            let tb = fb - Float(b0)

            for gy in 0..<targetSize {
                let fg = (Float(gy) / dstMax) * srcMax
                let g0 = min(cubeSize - 1, Int(fg))
                let g1 = min(cubeSize - 1, g0 + 1)
                let tg = fg - Float(g0)

                for rx in 0..<targetSize {
                    let fr = (Float(rx) / dstMax) * srcMax
                    let r0 = min(cubeSize - 1, Int(fr))
                    let r1 = min(cubeSize - 1, r0 + 1)
                    let tr = fr - Float(r0)

                    let c000 = sampleSrc(r0, g0, b0)
                    let c100 = sampleSrc(r1, g0, b0)
                    let c010 = sampleSrc(r0, g1, b0)
                    let c110 = sampleSrc(r1, g1, b0)
                    let c001 = sampleSrc(r0, g0, b1)
                    let c101 = sampleSrc(r1, g0, b1)
                    let c011 = sampleSrc(r0, g1, b1)
                    let c111 = sampleSrc(r1, g1, b1)

                    let c00 = c000 + (c100 - c000) * tr
                    let c10 = c010 + (c110 - c010) * tr
                    let c01 = c001 + (c101 - c001) * tr
                    let c11 = c011 + (c111 - c011) * tr

                    let c0 = c00 + (c10 - c00) * tg
                    let c1 = c01 + (c11 - c01) * tg
                    let c = c0 + (c1 - c0) * tb

                    data.append(SIMD4<Float>(c.x, c.y, c.z, 1.0))
                }
            }
        }

        return LUT3D(title: title, size: targetSize, data: data)
    }

    // MARK: - Compact 16-bit Binary .dlut Reader / Writer

    /// Writes a 3D LUT in compact 16-bit binary `.dlut` format:
    /// Magic `"DLUT"` (4B) + size (`UInt16`) + flags (`UInt16`) + `size^3 * 3` little-endian `UInt16` RGB samples.
    public static func writeBinaryLUT(_ lut: LUT3D, to url: URL) throws {
        var bytes = Data()
        bytes.reserveCapacity(8 + lut.data.count * 6)
        bytes.append(contentsOf: [0x44, 0x4C, 0x55, 0x54]) // "DLUT"
        var sz = UInt16(lut.size).littleEndian
        var flags = UInt16(0).littleEndian
        withUnsafeBytes(of: &sz) { bytes.append(contentsOf: $0) }
        withUnsafeBytes(of: &flags) { bytes.append(contentsOf: $0) }

        for v in lut.data {
            var r = UInt16(max(0, min(65535, (v.x * 65535.0).rounded()))).littleEndian
            var g = UInt16(max(0, min(65535, (v.y * 65535.0).rounded()))).littleEndian
            var b = UInt16(max(0, min(65535, (v.z * 65535.0).rounded()))).littleEndian
            withUnsafeBytes(of: &r) { bytes.append(contentsOf: $0) }
            withUnsafeBytes(of: &g) { bytes.append(contentsOf: $0) }
            withUnsafeBytes(of: &b) { bytes.append(contentsOf: $0) }
        }

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url, options: .atomic)
    }

    public static func parseBinaryLUT(url: URL, title: String? = nil) throws -> LUT3D {
        guard let bytes = try? Data(contentsOf: url) else {
            throw LUTParserError.fileReadFailed(url)
        }
        guard bytes.count >= 8,
              bytes[0] == 0x44, bytes[1] == 0x4C, bytes[2] == 0x55, bytes[3] == 0x54 else {
            throw LUTParserError.invalidFormat("Invalid DLUT magic header.")
        }

        let size = Int(UInt16(bytes[4]) | (UInt16(bytes[5]) << 8))
        let count = size * size * size
        let expectedBytes = 8 + count * 6
        guard size >= 2, bytes.count == expectedBytes else {
            throw LUTParserError.invalidFormat("Invalid DLUT byte length (\(bytes.count) != \(expectedBytes)).")
        }

        var data = [SIMD4<Float>]()
        data.reserveCapacity(count)
        bytes.withUnsafeBytes { rawPtr in
            let p = rawPtr.bindMemory(to: UInt8.self)
            for i in 0..<count {
                let off = 8 + i * 6
                let ur = UInt16(p[off]) | (UInt16(p[off + 1]) << 8)
                let ug = UInt16(p[off + 2]) | (UInt16(p[off + 3]) << 8)
                let ub = UInt16(p[off + 4]) | (UInt16(p[off + 5]) << 8)
                data.append(SIMD4<Float>(Float(ur) / 65535.0, Float(ug) / 65535.0, Float(ub) / 65535.0, 1.0))
            }
        }

        return LUT3D(
            title: title ?? url.deletingPathExtension().lastPathComponent,
            size: size,
            data: data
        )
    }
}
