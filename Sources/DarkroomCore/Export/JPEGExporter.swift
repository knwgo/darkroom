import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import Metal
import UniformTypeIdentifiers

public enum JPEGExporterError: LocalizedError {
    case cgImageCreationFailed
    case destinationCreationFailed(URL)
    case finalizeFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .cgImageCreationFailed:
            return "Failed to convert rendered Metal texture to CGImage."
        case .destinationCreationFailed(let url):
            return "Failed to create JPEG file at \(url.path)."
        case .finalizeFailed(let url):
            return "Failed to finalize JPEG write at \(url.path)."
        }
    }
}

public final class JPEGExporter: @unchecked Sendable {
    private let loader = RAWLoader()

    public init() {}

    public static func resolveDestinationURL(_ url: URL, policy: ExportConflictPolicy) -> URL {
        guard policy == .appendSuffix else { return url }
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            return url
        }
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var idx = 1
        while true {
            let name = ext.isEmpty ? "\(stem)_\(idx)" : "\(stem)_\(idx).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            idx += 1
        }
    }

    public static func encodeJPEGData(
        cgImage: CGImage,
        baseProperties: [CFString: Any],
        targetQuality: Double,
        maxFileSizeMB: Double?
    ) -> Data? {
        let clampedQuality = max(0.1, min(1.0, targetQuality))

        func encode(image: CGImage, quality: Double, props: [CFString: Any]) -> Data? {
            let data = NSMutableData()
            guard let dest = CGImageDestinationCreateWithData(
                data as CFMutableData,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            ) else { return nil }
            var p = props
            p[kCGImagePropertyPixelWidth] = image.width
            p[kCGImagePropertyPixelHeight] = image.height
            if var exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any] {
                exif[kCGImagePropertyExifPixelXDimension] = image.width
                exif[kCGImagePropertyExifPixelYDimension] = image.height
                p[kCGImagePropertyExifDictionary] = exif
            }
            p[kCGImageDestinationLossyCompressionQuality] = quality
            CGImageDestinationAddImage(dest, image, p as CFDictionary)
            guard CGImageDestinationFinalize(dest) else { return nil }
            return data as Data
        }

        guard let first = encode(image: cgImage, quality: clampedQuality, props: baseProperties) else {
            return nil
        }

        guard let maxMB = maxFileSizeMB, maxMB > 0 else {
            return first
        }

        let maxBytes = max(10_240, Int((maxMB * 1024.0 * 1024.0).rounded()))
        if first.count <= maxBytes {
            return first
        }

        // Strip bulky camera-maker proprietary blobs (keep standard EXIF/TIFF) to save bytes losslessly
        var cleanProps = baseProperties
        cleanProps.removeValue(forKey: kCGImagePropertyMakerNikonDictionary)

        if let cleanFirst = encode(image: cgImage, quality: clampedQuality, props: cleanProps),
           cleanFirst.count <= maxBytes {
            return cleanFirst
        }

        // Stage 1: Full-resolution binary search above visually-lossless quality floor (0.78)
        let qualityFloor = min(clampedQuality, 0.78)
        if let floorData = encode(image: cgImage, quality: qualityFloor, props: cleanProps) {
            if floorData.count <= maxBytes {
                var lo = qualityFloor
                var hi = clampedQuality
                var best = floorData
                for _ in 0..<5 {
                    let mid = (lo + hi) * 0.5
                    if let d = encode(image: cgImage, quality: mid, props: cleanProps), d.count <= maxBytes {
                        best = d
                        lo = mid
                    } else {
                        hi = mid
                    }
                }
                return best
            }

            // Stage 2: Quality-First Lanczos Downscale (keeps crisp >=0.78 JPEG quality instead of blocky low quality)
            let ci = CIImage(cgImage: cgImage)
            let srcExtent = ci.extent
            let clampedCI = ci.clampedToExtent()
            let ctx = CIContext(options: [.cacheIntermediates: false])
            var scale = min(0.92, sqrt(Double(maxBytes) / Double(max(1, floorData.count))) * 0.96)

            for _ in 0..<4 {
                let s = max(0.1, scale)
                let targetW = max(1, Int((srcExtent.width * s).rounded()))
                let targetH = max(1, Int((srcExtent.height * s).rounded()))
                let lanczos = CIFilter(name: "CILanczosScaleTransform")
                lanczos?.setValue(clampedCI, forKey: kCIInputImageKey)
                lanczos?.setValue(s, forKey: kCIInputScaleKey)
                lanczos?.setValue(1.0, forKey: kCIInputAspectRatioKey)
                let scaled = (lanczos?.outputImage ?? clampedCI.transformed(by: CGAffineTransform(scaleX: s, y: s)))
                    .cropped(to: CGRect(x: 0, y: 0, width: targetW, height: targetH))
                if targetW >= 64, targetH >= 64,
                   let smallCG = ctx.createCGImage(scaled, from: scaled.extent, format: .RGBA8, colorSpace: cgImage.colorSpace) {
                    if let dFloor = encode(image: smallCG, quality: qualityFloor, props: cleanProps), dFloor.count <= maxBytes {
                        var lo = qualityFloor
                        var hi = min(0.92, clampedQuality)
                        var best = dFloor
                        for _ in 0..<4 {
                            let mid = (lo + hi) * 0.5
                            if let d = encode(image: smallCG, quality: mid, props: cleanProps), d.count <= maxBytes {
                                best = d
                                lo = mid
                            } else {
                                hi = mid
                            }
                        }
                        return best
                    }
                }
                scale *= 0.76
            }
        }

        // Last-resort fallback for extreme tiny limits
        return encode(image: cgImage, quality: 0.55, props: cleanProps) ?? first
    }

    private static func maxRequestedLongEdge(for spec: JPEGExportSpec) -> Int? {
        let primaryLongEdge = spec.resolutionPreset.maxLongEdge
        let companionLongEdge = spec.companion?.resolutionPreset.maxLongEdge
        if primaryLongEdge == nil || (spec.companion != nil && companionLongEdge == nil) {
            return nil
        } else if let p = primaryLongEdge, let c = companionLongEdge {
            return max(p, c)
        } else {
            return primaryLongEdge ?? companionLongEdge
        }
    }

    /// Unified single-render export pipeline: develops the GPU master print ONCE at the highest requested
    /// resolution (preserving extended-gamut P3/AdobeRGB colors and exact One-of-One analog print parity),
    /// then produces both the primary JPEG and any companion JPEG via Lanczos optical downscaling.
    @discardableResult
    public func exportFromLinearTexture(
        sourceTex: MTLTexture,
        rawProperties: [CFString: Any] = [:],
        params: EditParameters,
        lut: LUT3D?,
        spec: JPEGExportSpec,
        renderEngine: RenderEngine,
        destinationURL: URL,
        blindRecipe: BlindDevelopRecipe? = nil,
        grainPhysics: GrainPhysicsOptions = GrainPhysicsOptions(),
        grainSeed: UInt32 = 0
    ) throws -> (primaryURL: URL, companionURL: URL?) {
        let maxTargetEdge = Self.maxRequestedLongEdge(for: spec)

        var baseProperties: [CFString: Any] = [
            kCGImagePropertyOrientation: 1
        ]

        if spec.preserveEXIF {
            if let exif = rawProperties[kCGImagePropertyExifDictionary] {
                baseProperties[kCGImagePropertyExifDictionary] = exif
            }
            if var tiff = rawProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                baseProperties[kCGImagePropertyTIFFDictionary] = tiff
            }
            if let makerNikon = rawProperties[kCGImagePropertyMakerNikonDictionary] {
                baseProperties[kCGImagePropertyMakerNikonDictionary] = makerNikon
            }
            if !spec.stripGPS, let gps = rawProperties[kCGImagePropertyGPSDictionary] {
                baseProperties[kCGImagePropertyGPSDictionary] = gps
            }
        }

        if let recipe = blindRecipe {
            let stockName = lut?.title ?? CuratedFilmCatalog.stock(for: params.filmLUT.selectedPresetID)?.name
            let stamp = recipe.exifStamp(filmStockName: stockName)

            var exifDict = (baseProperties[kCGImagePropertyExifDictionary] as? [CFString: Any]) ?? [:]
            exifDict[kCGImagePropertyExifUserComment] = stamp
            baseProperties[kCGImagePropertyExifDictionary] = exifDict

            var tiffDict = (baseProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]) ?? [:]
            tiffDict[kCGImagePropertyTIFFImageDescription] = stamp
            baseProperties[kCGImagePropertyTIFFDictionary] = tiffDict
        }

        guard let extendedSRGBSpace = CGColorSpace(name: CGColorSpace.extendedSRGB)
                ?? CGColorSpace(name: CGColorSpace.sRGB) else {
            throw JPEGExporterError.cgImageCreationFailed
        }
        let targetColorSpace = spec.colorSpace.cgColorSpace
        let exportContext = renderEngine.ciContext

        // 1. Develop the master print ONCE on the GPU
        let masterTex = try renderEngine.render(
            source: sourceTex,
            params: params,
            lut: lut,
            targetMaxLongEdge: maxTargetEdge,
            blindRecipe: blindRecipe,
            grainPhysics: grainPhysics,
            grainSeed: grainSeed
        )

        guard var masterCI = CIImage(
            mtlTexture: masterTex,
            options: [.colorSpace: extendedSRGBSpace]
        ) else {
            throw JPEGExporterError.cgImageCreationFailed
        }
        let masterW = CGFloat(masterTex.width)
        let masterH = CGFloat(masterTex.height)
        masterCI = masterCI
            .transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -masterH))
            .cropped(to: CGRect(x: 0, y: 0, width: masterW, height: masterH))

        // 2. Write each requested output size from the single master print
        func writeVariant(targetEdge: Int?, maxSizeMB: Double?, destURL: URL) throws -> URL {
            let targetDims = RenderEngine.computeOutputDimensions(
                sourceWidth: sourceTex.width,
                sourceHeight: sourceTex.height,
                geometry: params.geometry,
                targetMaxLongEdge: targetEdge
            )
            let variantCI: CIImage
            let outBounds: CGRect
            if targetDims.width < masterTex.width || targetDims.height < masterTex.height {
                let scaleX = Double(targetDims.width) / Double(max(1, masterTex.width))
                let scaleY = Double(targetDims.height) / Double(max(1, masterTex.height))
                let scale = min(1.0, (scaleX + scaleY) * 0.5)
                let aspect = scaleY > 1e-6 ? (scaleX / scaleY) : 1.0
                let clamped = masterCI.clampedToExtent()
                let lanczos = CIFilter(name: "CILanczosScaleTransform")
                lanczos?.setValue(clamped, forKey: kCIInputImageKey)
                lanczos?.setValue(scaleY, forKey: kCIInputScaleKey)
                lanczos?.setValue(aspect, forKey: kCIInputAspectRatioKey)
                outBounds = CGRect(x: 0, y: 0, width: targetDims.width, height: targetDims.height)
                variantCI = (lanczos?.outputImage ?? clamped.transformed(by: CGAffineTransform(scaleX: scale, y: scale)))
                    .cropped(to: outBounds)
            } else {
                outBounds = CGRect(x: 0, y: 0, width: masterW, height: masterH)
                variantCI = masterCI
            }

            guard let cgImage = exportContext.createCGImage(
                variantCI,
                from: outBounds,
                format: .RGBA8,
                colorSpace: targetColorSpace
            ) else {
                throw JPEGExporterError.cgImageCreationFailed
            }

            guard let jpegData = Self.encodeJPEGData(
                cgImage: cgImage,
                baseProperties: baseProperties,
                targetQuality: spec.quality,
                maxFileSizeMB: maxSizeMB
            ) else {
                throw JPEGExporterError.finalizeFailed(destURL)
            }

            let resolvedURL = Self.resolveDestinationURL(destURL, policy: spec.conflictPolicy)
            let parentDir = resolvedURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
            try jpegData.write(to: resolvedURL, options: .atomic)
            return resolvedURL
        }

        let primaryURL = try writeVariant(
            targetEdge: spec.resolutionPreset.maxLongEdge,
            maxSizeMB: spec.maxFileSizeMB,
            destURL: destinationURL
        )

        var companionURL: URL?
        if let comp = spec.companion {
            let dir = primaryURL.deletingLastPathComponent()
            let ext = destinationURL.pathExtension.isEmpty ? "jpg" : destinationURL.pathExtension
            let stem = destinationURL.deletingPathExtension().lastPathComponent
            let compBaseURL = dir.appendingPathComponent("\(stem)\(comp.suffix).\(ext)")
            companionURL = try writeVariant(
                targetEdge: comp.resolutionPreset.maxLongEdge,
                maxSizeMB: comp.maxFileSizeMB,
                destURL: compBaseURL
            )
        }

        return (primaryURL, companionURL)
    }

    @discardableResult
    public func export(
        rawURL: URL,
        metadata: RAWMetadata,
        params: EditParameters,
        lut: LUT3D?,
        spec: JPEGExportSpec,
        renderEngine: RenderEngine,
        destinationURL: URL,
        blindRecipe: BlindDevelopRecipe? = nil,
        grainPhysics: GrainPhysicsOptions = GrainPhysicsOptions()
    ) throws -> URL {
        return try autoreleasepool {
            let maxTargetEdge = Self.maxRequestedLongEdge(for: spec)
            let decodeLongEdge = RenderEngine.requiredSourceLongEdge(
                sourceWidth: metadata.width,
                sourceHeight: metadata.height,
                geometry: params.geometry,
                targetMaxLongEdge: maxTargetEdge
            )

            let sourceTex = try loader.decodeToLinearTexture(
                url: rawURL,
                maxLongEdge: decodeLongEdge,
                device: renderEngine.device,
                ciContext: renderEngine.ciContext
            )

            let result = try exportFromLinearTexture(
                sourceTex: sourceTex,
                rawProperties: metadata.rawProperties,
                params: params,
                lut: lut,
                spec: spec,
                renderEngine: renderEngine,
                destinationURL: destinationURL,
                blindRecipe: blindRecipe,
                grainPhysics: grainPhysics,
                grainSeed: RenderEngine.grainSeed(for: rawURL)
            )
            return result.primaryURL
        }
    }
}
