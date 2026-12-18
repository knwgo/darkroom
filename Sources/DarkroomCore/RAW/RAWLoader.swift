import Foundation
import CoreImage
import CoreGraphics
import ImageIO
import Metal

public enum RAWLoaderError: LocalizedError {
    case unsupportedFormat(String)
    case fileNotFound(URL)
    case metadataReadFailed(URL)
    case rawDecodeFailed(URL)
    case textureCreationFailed

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "Unsupported file format '.\(ext)'. Darkroom only supports camera RAW files (e.g., NEF, ARW, CR3, RAF, DNG)."
        case .fileNotFound(let url):
            return "RAW file not found: \(url.path)"
        case .metadataReadFailed(let url):
            return "Failed to read metadata from RAW file: \(url.lastPathComponent)"
        case .rawDecodeFailed(let url):
            return "Failed to decode RAW image: \(url.lastPathComponent)"
        case .textureCreationFailed:
            return "Failed to allocate Metal texture for RAW image."
        }
    }
}

public final class RAWLoader: Sendable {
    public static let supportedExtensions: Set<String> = [
        "nef", "nrw", "arw", "cr2", "cr3", "raf", "dng",
        "orf", "rw2", "pef", "srw", "iiq", "3fr", "erf",
        "kdc", "mrw", "raw"
    ]

    public static func isSupportedRAW(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return !ext.isEmpty && supportedExtensions.contains(ext)
    }

    public init() {}

    /// Applies EXIF/TIFF orientation (`5...8` swap width & height) to raw sensor pixel dimensions
    /// so metadata dimensions match `CIRAWFilter.outputImage` upright coordinates.
    public static func orientedDimensions(rawWidth: Int, rawHeight: Int, orientation: Int?) -> (width: Int, height: Int) {
        if let o = orientation, (5...8).contains(o) {
            return (rawHeight, rawWidth)
        }
        return (rawWidth, rawHeight)
    }

    public func loadMetadata(from url: URL) throws -> RAWMetadata {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RAWLoaderError.fileNotFound(url)
        }
        guard Self.isSupportedRAW(url: url) else {
            throw RAWLoaderError.unsupportedFormat(url.pathExtension)
        }
        let srcOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, srcOptions as CFDictionary) else {
            throw RAWLoaderError.metadataReadFailed(url)
        }

        let rawProps = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]) ?? [:]
        let tiff = rawProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = rawProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let orientation = (rawProps[kCGImagePropertyOrientation] as? Int)
            ?? (tiff?[kCGImagePropertyTIFFOrientation] as? Int)

        var width = rawProps[kCGImagePropertyPixelWidth] as? Int ?? 0
        var height = rawProps[kCGImagePropertyPixelHeight] as? Int ?? 0
        if width > 0 && height > 0 {
            let oriented = Self.orientedDimensions(rawWidth: width, rawHeight: height, orientation: orientation)
            width = oriented.width
            height = oriented.height
        }

        // Fallback to CIRAWFilter oriented output extent (or nativeSize) if ImageIO dimensions are missing
        if width == 0 || height == 0 {
            if let filter = CIRAWFilter(imageURL: url) {
                if let ext = filter.outputImage?.extent, ext.width > 0, ext.height > 0 {
                    width = Int(ext.width.rounded())
                    height = Int(ext.height.rounded())
                } else {
                    let oriented = Self.orientedDimensions(
                        rawWidth: Int(filter.nativeSize.width),
                        rawHeight: Int(filter.nativeSize.height),
                        orientation: orientation
                    )
                    width = oriented.width
                    height = oriented.height
                }
            }
        }

        let make = tiff?[kCGImagePropertyTIFFMake] as? String
        let model = tiff?[kCGImagePropertyTIFFModel] as? String
        let lens = exif?[kCGImagePropertyExifLensModel] as? String
        let focalLength = exif?[kCGImagePropertyExifFocalLength] as? Double
        let aperture = exif?[kCGImagePropertyExifFNumber] as? Double
        let shutter = exif?[kCGImagePropertyExifExposureTime] as? Double
        let isoList = exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int]
        let iso = isoList?.first

        return RAWMetadata(
            fileName: url.lastPathComponent,
            fileURL: url,
            width: width,
            height: height,
            cameraMake: make,
            cameraModel: model,
            lensModel: lens,
            focalLength: focalLength,
            aperture: aperture,
            shutterSpeed: shutter,
            iso: iso,
            rawProperties: rawProps
        )
    }

    /// Reads the strict EXIF capture date (`DateTimeOriginal`, falling back only to `DateTimeDigitized`).
    /// Never uses file modification date or TIFF DateTime. Returns `YYYY.MM.DD` or `nil`.
    public func loadCaptureDateString(from url: URL) -> String? {
        let srcOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, srcOptions as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] else {
            return nil
        }

        let rawDate = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String)
        guard let dateStr = rawDate?.trimmingCharacters(in: .whitespacesAndNewlines),
              dateStr.count >= 10 else {
            return nil
        }

        let datePart = String(dateStr.prefix(10))
        let parts = datePart.split(separator: ":")
        guard parts.count == 3,
              let year = Int(parts[0]), (1900...2100).contains(year),
              let month = Int(parts[1]), (1...12).contains(month),
              let day = Int(parts[2]), (1...31).contains(day) else {
            return nil
        }

        return String(format: "%04d.%02d.%02d", year, month, day)
    }

    /// Reads the strict EXIF capture timestamp (`DateTimeOriginal`, falling back to `DateTimeDigitized`)
    /// at 1-second precision for burst-group detection during Light Table culling.
    public func loadCaptureTimestamp(from url: URL) -> Date? {
        let srcOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, srcOptions as CFDictionary),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] else {
            return nil
        }

        let rawDate = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String)
        guard let dateStr = rawDate?.trimmingCharacters(in: .whitespacesAndNewlines),
              dateStr.count >= 19 else {
            return nil
        }

        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return fmt.date(from: String(dateStr.prefix(19)))
    }

    /// Decodes a RAW file into a 16-bit half-float linear sRGB Metal texture.
    /// Top-left of the photo corresponds to Metal texture (0, 0).
    /// Pass `commandQueue` (matching `ciContext`'s backing queue) whenever the returned texture will be
    /// consumed on a *different* `MTLCommandQueue` (e.g. `backgroundCIContext` -> main `commandQueue`),
    /// so GPU writes are committed and completed before returning.
    public func decodeToLinearTexture(
        url: URL,
        maxLongEdge: Int? = 2048,
        device: MTLDevice,
        ciContext: CIContext,
        commandQueue: MTLCommandQueue? = nil
    ) throws -> MTLTexture {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RAWLoaderError.fileNotFound(url)
        }
        guard Self.isSupportedRAW(url: url) else {
            throw RAWLoaderError.unsupportedFormat(url.pathExtension)
        }
        guard let rawFilter = CIRAWFilter(imageURL: url) else {
            throw RAWLoaderError.rawDecodeFailed(url)
        }

        let nativeSize = rawFilter.nativeSize
        let nativeLong = max(nativeSize.width, nativeSize.height)
        if let maxEdge = maxLongEdge, nativeLong > 0 {
            let scale = min(1.0, Double(maxEdge) / Double(nativeLong))
            rawFilter.scaleFactor = Float(scale)
        } else {
            rawFilter.scaleFactor = 1.0
        }

        // True scene-referred linear RAW decode:
        // Disable Apple's consumer per-channel auto-boost (`boostAmount`, `boostShadowAmount`), which
        // over-lifts midtones, flattens shadow depth, and desaturates warm highlights (e.g. washing
        // golden sunsets into milky yellow-white). Keep `extendedDynamicRangeAmount = 2.0` so sensor
        // highlights > 1.0 remain unclipped, and apply pure linear +0.66 EV normalization so camera
        // 18% middle gray lands cleanly on 0.18 linear before our H&D Filmic Base Curve.
        rawFilter.isDraftModeEnabled = false
        rawFilter.boostAmount = 0.0
        rawFilter.boostShadowAmount = 0.0
        rawFilter.extendedDynamicRangeAmount = 2.0
        rawFilter.exposure = 0.66

        guard var outputImage = rawFilter.outputImage else {
            throw RAWLoaderError.rawDecodeFailed(url)
        }

        let extent = outputImage.extent
        let outWidth = max(1, Int(extent.width.rounded()))
        let outHeight = max(1, Int(extent.height.rounded()))

        // Normalize origin to (0, 0) and flip Y so Metal texture row 0 is top of image
        outputImage = outputImage
            .transformed(by: CGAffineTransform(translationX: -extent.origin.x, y: -extent.origin.y))
            .transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -extent.height))

        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: outWidth,
            height: outHeight,
            mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        desc.storageMode = .private

        guard let texture = device.makeTexture(descriptor: desc) else {
            throw RAWLoaderError.textureCreationFailed
        }

        guard let linearSRGB = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) else {
            throw RAWLoaderError.textureCreationFailed
        }

        let renderBounds = CGRect(x: 0, y: 0, width: outWidth, height: outHeight)
        if let queue = commandQueue, let cmdBuf = queue.makeCommandBuffer() {
            ciContext.render(
                outputImage,
                to: texture,
                commandBuffer: cmdBuf,
                bounds: renderBounds,
                colorSpace: linearSRGB
            )
            cmdBuf.commit()
            cmdBuf.waitUntilCompleted()
        } else {
            ciContext.render(
                outputImage,
                to: texture,
                commandBuffer: nil,
                bounds: renderBounds,
                colorSpace: linearSRGB
            )
        }

        return texture
    }

    /// Extracts a fast embedded JPEG thumbnail (or falls back to draft RAW decode) for Contact Sheet / Loupe.
    public func loadThumbnail(from url: URL, maxPixelSize: Int = 480) -> CGImage? {
        let srcOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard FileManager.default.fileExists(atPath: url.path),
              Self.isSupportedRAW(url: url),
              let source = CGImageSourceCreateWithURL(url as CFURL, srcOptions as CFDictionary) else {
            return nil
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailFromImageAlways: false,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixelSize),
            kCGImageSourceCreateThumbnailWithTransform: true
        ]

        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return cgImage
        }

        // Fallback: draft-mode CIRAWFilter thumbnail
        guard let rawFilter = CIRAWFilter(imageURL: url) else { return nil }
        let nativeLong = max(rawFilter.nativeSize.width, rawFilter.nativeSize.height)
        if nativeLong > 0 {
            rawFilter.scaleFactor = Float(min(1.0, Double(maxPixelSize) / Double(nativeLong)))
        }
        rawFilter.isDraftModeEnabled = true
        guard let ciImg = rawFilter.outputImage else { return nil }
        let ctx = CIContext(options: [.useSoftwareRenderer: false])
        return ctx.createCGImage(ciImg, from: ciImg.extent)
    }
}
