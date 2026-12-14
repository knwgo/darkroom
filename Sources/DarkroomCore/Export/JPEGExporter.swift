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
            p[kCGImageDestinationLossyCompressionQuality] = quality
            p[kCGImageDestinationOptimizeColorForSharing] = true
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
            let ctx = CIContext(options: [.cacheIntermediates: false])
            var scale = min(0.92, sqrt(Double(maxBytes) / Double(max(1, floorData.count))) * 0.96)

            for _ in 0..<4 {
                let lanczos = CIFilter(name: "CILanczosScaleTransform")
                lanczos?.setValue(ci, forKey: kCIInputImageKey)
                lanczos?.setValue(max(0.1, scale), forKey: kCIInputScaleKey)
                lanczos?.setValue(1.0, forKey: kCIInputAspectRatioKey)
                let scaled = lanczos?.outputImage ?? ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let extent = scaled.extent.integral
                if extent.width >= 64, extent.height >= 64,
                   let smallCG = ctx.createCGImage(scaled, from: extent, format: .RGBA8, colorSpace: cgImage.colorSpace) {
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
            let primaryLongEdge = spec.resolutionPreset.maxLongEdge
            let companionLongEdge = spec.companion?.resolutionPreset.maxLongEdge
            let maxTargetEdge: Int?
            if primaryLongEdge == nil || (spec.companion != nil && companionLongEdge == nil) {
                maxTargetEdge = nil
            } else if let p = primaryLongEdge, let c = companionLongEdge {
                maxTargetEdge = max(p, c)
            } else {
                maxTargetEdge = primaryLongEdge ?? companionLongEdge
            }

            // Determine decode resolution needed so cropped output still hits targetMaxLongEdge
            let decodeLongEdge: Int?
            if let targetEdge = maxTargetEdge {
                let cropFactor = Double(max(0.05, max(params.geometry.cropWidth, params.geometry.cropHeight)))
                let needed = Int((Double(targetEdge) / cropFactor).rounded(.up))
                let nativeLong = max(metadata.width, metadata.height)
                decodeLongEdge = (nativeLong > 0 && needed >= nativeLong) ? nil : needed
            } else {
                decodeLongEdge = nil
            }

            let sourceTex = try loader.decodeToLinearTexture(
                url: rawURL,
                maxLongEdge: decodeLongEdge,
                device: renderEngine.device,
                ciContext: renderEngine.ciContext
            )

            var baseProperties: [CFString: Any] = [
                kCGImagePropertyOrientation: 1
            ]

            if spec.preserveEXIF {
                if let exif = metadata.rawProperties[kCGImagePropertyExifDictionary] {
                    baseProperties[kCGImagePropertyExifDictionary] = exif
                }
                if var tiff = metadata.rawProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                    tiff[kCGImagePropertyTIFFOrientation] = 1
                    baseProperties[kCGImagePropertyTIFFDictionary] = tiff
                }
                if let makerNikon = metadata.rawProperties[kCGImagePropertyMakerNikonDictionary] {
                    baseProperties[kCGImagePropertyMakerNikonDictionary] = makerNikon
                }
                if !spec.stripGPS, let gps = metadata.rawProperties[kCGImagePropertyGPSDictionary] {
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

            guard let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
                throw JPEGExporterError.cgImageCreationFailed
            }
            let targetColorSpace = spec.colorSpace.cgColorSpace
            let exportContext = CIContext(mtlDevice: renderEngine.device, options: [
                .workingColorSpace: srgbSpace,
                .cacheIntermediates: false
            ])

            func renderAndWrite(targetEdge: Int?, maxSizeMB: Double?, destURL: URL) throws -> URL {
                let renderedTex = try renderEngine.render(
                    source: sourceTex,
                    params: params,
                    lut: lut,
                    targetMaxLongEdge: targetEdge,
                    blindRecipe: blindRecipe,
                    grainPhysics: grainPhysics
                )

                guard var ciImage = CIImage(
                    mtlTexture: renderedTex,
                    options: [.colorSpace: srgbSpace]
                ) else {
                    throw JPEGExporterError.cgImageCreationFailed
                }

                let w = CGFloat(renderedTex.width)
                let h = CGFloat(renderedTex.height)
                ciImage = ciImage.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -h))

                guard let cgImage = exportContext.createCGImage(
                    ciImage,
                    from: CGRect(x: 0, y: 0, width: w, height: h),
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

            let primaryURL = try renderAndWrite(
                targetEdge: spec.resolutionPreset.maxLongEdge,
                maxSizeMB: spec.maxFileSizeMB,
                destURL: destinationURL
            )

            if let comp = spec.companion {
                let dir = primaryURL.deletingLastPathComponent()
                let ext = destinationURL.pathExtension.isEmpty ? "jpg" : destinationURL.pathExtension
                let stem = destinationURL.deletingPathExtension().lastPathComponent
                let compBaseURL = dir.appendingPathComponent("\(stem)\(comp.suffix).\(ext)")
                _ = try renderAndWrite(
                    targetEdge: comp.resolutionPreset.maxLongEdge,
                    maxSizeMB: comp.maxFileSizeMB,
                    destURL: compBaseURL
                )
            }

            return primaryURL
        }
    }
}
