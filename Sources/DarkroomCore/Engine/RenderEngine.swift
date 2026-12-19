import Foundation
import CoreImage
import Metal
import simd

public enum RenderEngineError: LocalizedError {
    case metalUnavailable
    case shaderCompilationFailed(String)
    case pipelineCreationFailed(String)
    case textureAllocationFailed
    case commandBufferFailed

    public var errorDescription: String? {
        switch self {
        case .metalUnavailable:
            return "Metal GPU device is not available on this Mac."
        case .shaderCompilationFailed(let msg):
            return "Metal shader compilation failed: \(msg)"
        case .pipelineCreationFailed(let msg):
            return "Failed to create Metal pipeline: \(msg)"
        case .textureAllocationFailed:
            return "Failed to allocate Metal texture."
        case .commandBufferFailed:
            return "Metal command buffer execution failed."
        }
    }
}

public struct ProcessUniforms {
    public var basic0: SIMD4<Float>
    public var basic1: SIMD4<Float>
    public var split0: SIMD4<Float>
    public var split1: SIMD4<Float>
    public var lutMin: SIMD4<Float>
    public var lutMax: SIMD4<Float>
    public var grain0: SIMD4<Float>
    public var cropRect: SIMD4<Float>
    public var dimensions: SIMD4<Float>
    public var wbGain: SIMD4<Float>
    public var grainPhysics: SIMD4<Float>
    public var optics0: SIMD4<Float>
    public var optics1: SIMD4<Float>
    public var film0: SIMD4<Float>
}

public struct DisplayUniforms {
    public var viewTransform: SIMD4<Float>

    public init(viewTransform: SIMD4<Float>) {
        self.viewTransform = viewTransform
    }
}

public struct DisplayFragmentUniforms {
    public var flags: SIMD4<Float>         // x: isLinearSource
    public var viewTransform: SIMD4<Float> // scaleX, scaleY, offsetX, offsetY
    public var loupe0: SIMD4<Float>        // centerPxX, centerPxY, radiusPx, magnification
    public var loupe1: SIMD4<Float>        // active (0/1), drawableW, drawableH, 0

    public init(
        flags: SIMD4<Float>,
        viewTransform: SIMD4<Float>,
        loupe0: SIMD4<Float>,
        loupe1: SIMD4<Float>
    ) {
        self.flags = flags
        self.viewTransform = viewTransform
        self.loupe0 = loupe0
        self.loupe1 = loupe1
    }
}

public struct BlindUniforms {
    public var meta: SIMD4<Float>
    public var leak0: SIMD4<Float>
    public var leak1: SIMD4<Float>
    public var leakColor: SIMD4<Float>
    public var leakColor2: SIMD4<Float>
    public var uneven0: SIMD4<Float>
    public var misc: SIMD4<Float>
    public var scratch0: SIMD4<Float>
}

public struct HistogramData: Sendable {
    public let red: [Float]
    public let green: [Float]
    public let blue: [Float]
    public let luma: [Float]
    public let shadowClipped: Bool
    public let highlightClipped: Bool

    public static let empty = HistogramData(
        red: [Float](repeating: 0, count: 128),
        green: [Float](repeating: 0, count: 128),
        blue: [Float](repeating: 0, count: 128),
        luma: [Float](repeating: 0, count: 128),
        shadowClipped: false,
        highlightClipped: false
    )
}

public final class RenderEngine: @unchecked Sendable {
    public let device: MTLDevice
    public let commandQueue: MTLCommandQueue
    public let backgroundCommandQueue: MTLCommandQueue
    public let ciContext: CIContext
    /// Dedicated low-priority CIContext on a separate Metal command queue for background full-res RAW
    /// demosaicing, neighbor proxy prefetching, and Light-Table thumbnails so interactive 2048px switching never stalls.
    public let backgroundCIContext: CIContext
    public let computePipeline: MTLComputePipelineState
    public let halationExtractPipeline: MTLComputePipelineState
    public let halationBlurPipeline: MTLComputePipelineState
    public let halationCompositePipeline: MTLComputePipelineState
    public let clarityPreparePipeline: MTLComputePipelineState
    public let clarityABPipeline: MTLComputePipelineState
    public let clarityCompositePipeline: MTLComputePipelineState
    public let filmGrainPipeline: MTLComputePipelineState
    public let blindDevelopPipeline: MTLComputePipelineState
    public let lightLeakRenderPipeline: MTLComputePipelineState
    public let lightLeakSmearPipeline: MTLComputePipelineState
    public let lightLeakAccumulatePipeline: MTLComputePipelineState
    public let histogramPipeline: MTLComputePipelineState
    public let displayPipeline: MTLRenderPipelineState

    private let dummyLUTTexture: MTLTexture
    private let dummyLeakTexture: MTLTexture
    private let cacheLock = NSLock()
    private var cachedCurveTexture: MTLTexture?
    private var cachedCurves: ToneCurves?

    private var cachedLUTTexture: MTLTexture?
    private var cachedLUTID: UUID?

    // Dedicated scratch pool for interactive preview rendering (used only by renderPreviewAsync)
    private let previewLock = NSLock()
    private var isPreviewPoolInFlight: Bool = false
    private var previewOutputRing: [MTLTexture] = []
    private var previewRingIndex: Int = 0
    private var previewWorkTex0: MTLTexture?
    private var previewWorkTex1: MTLTexture?
    private var previewMistA: MTLTexture?
    private var previewMistB: MTLTexture?
    private var previewHaloA: MTLTexture?
    private var previewHaloB: MTLTexture?
    private let histogramBins: Int = 128
    private let histogramBufferLength: Int = (128 * 4 + 2) * MemoryLayout<UInt32>.stride

    public init() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            throw RenderEngineError.metalUnavailable
        }
        self.device = device
        self.commandQueue = queue
        let linearSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
        self.ciContext = CIContext(mtlCommandQueue: queue, options: [
            .workingColorSpace: linearSpace,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false
        ])
        let bgQueue = device.makeCommandQueue() ?? queue
        self.backgroundCommandQueue = bgQueue
        self.backgroundCIContext = CIContext(mtlCommandQueue: bgQueue, options: [
            .workingColorSpace: linearSpace,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
            .priorityRequestLow: true
        ])

        let library: MTLLibrary
        do {
            let opts = MTLCompileOptions()
            library = try device.makeLibrary(source: ShaderSource.metalSource, options: opts)
        } catch {
            throw RenderEngineError.shaderCompilationFailed(error.localizedDescription)
        }

        guard let processFn = library.makeFunction(name: "darkroom_process"),
              let extractFn = library.makeFunction(name: "halation_extract"),
              let blurFn = library.makeFunction(name: "halation_blur"),
              let compFn = library.makeFunction(name: "halation_composite"),
              let clarPrepFn = library.makeFunction(name: "clarity_prepare"),
              let clarABFn = library.makeFunction(name: "clarity_ab"),
              let clarCompFn = library.makeFunction(name: "clarity_composite"),
              let grainFn = library.makeFunction(name: "film_grain_apply"),
              let blindFn = library.makeFunction(name: "blind_develop_apply"),
              let leakRenderFn = library.makeFunction(name: "light_leak_render"),
              let leakSmearFn = library.makeFunction(name: "light_leak_smear"),
              let leakAccFn = library.makeFunction(name: "light_leak_accumulate"),
              let histFn = library.makeFunction(name: "darkroom_histogram") else {
            throw RenderEngineError.pipelineCreationFailed("Missing compute kernels")
        }
        do {
            self.computePipeline = try device.makeComputePipelineState(function: processFn)
            self.halationExtractPipeline = try device.makeComputePipelineState(function: extractFn)
            self.halationBlurPipeline = try device.makeComputePipelineState(function: blurFn)
            self.halationCompositePipeline = try device.makeComputePipelineState(function: compFn)
            self.clarityPreparePipeline = try device.makeComputePipelineState(function: clarPrepFn)
            self.clarityABPipeline = try device.makeComputePipelineState(function: clarABFn)
            self.clarityCompositePipeline = try device.makeComputePipelineState(function: clarCompFn)
            self.filmGrainPipeline = try device.makeComputePipelineState(function: grainFn)
            self.blindDevelopPipeline = try device.makeComputePipelineState(function: blindFn)
            self.lightLeakRenderPipeline = try device.makeComputePipelineState(function: leakRenderFn)
            self.lightLeakSmearPipeline = try device.makeComputePipelineState(function: leakSmearFn)
            self.lightLeakAccumulatePipeline = try device.makeComputePipelineState(function: leakAccFn)
            self.histogramPipeline = try device.makeComputePipelineState(function: histFn)
        } catch {
            throw RenderEngineError.pipelineCreationFailed(error.localizedDescription)
        }

        guard let vertFn = library.makeFunction(name: "display_vertex"),
              let fragFn = library.makeFunction(name: "display_fragment") else {
            throw RenderEngineError.pipelineCreationFailed("Missing display shaders")
        }
        let rpDesc = MTLRenderPipelineDescriptor()
        rpDesc.vertexFunction = vertFn
        rpDesc.fragmentFunction = fragFn
        rpDesc.colorAttachments[0].pixelFormat = .bgra8Unorm
        do {
            self.displayPipeline = try device.makeRenderPipelineState(descriptor: rpDesc)
        } catch {
            throw RenderEngineError.pipelineCreationFailed(error.localizedDescription)
        }

        // Create 2x2x2 dummy 3D texture
        let dummyDesc = MTLTextureDescriptor()
        dummyDesc.textureType = .type3D
        dummyDesc.pixelFormat = .rgba32Float
        dummyDesc.width = 2
        dummyDesc.height = 2
        dummyDesc.depth = 2
        dummyDesc.usage = [.shaderRead]
        guard let dummy = device.makeTexture(descriptor: dummyDesc) else {
            throw RenderEngineError.textureAllocationFailed
        }
        let zeros = [SIMD4<Float>](repeating: SIMD4<Float>(0, 0, 0, 1), count: 8)
        zeros.withUnsafeBytes { ptr in
            dummy.replace(
                region: MTLRegionMake3D(0, 0, 0, 2, 2, 2),
                mipmapLevel: 0,
                slice: 0,
                withBytes: ptr.baseAddress!,
                bytesPerRow: 2 * MemoryLayout<SIMD4<Float>>.stride,
                bytesPerImage: 2 * 2 * MemoryLayout<SIMD4<Float>>.stride
            )
        }
        self.dummyLUTTexture = dummy

        // Create 1x1 dummy zero texture for light-leak slot when no leak is active
        let dummyLeakDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: 1,
            height: 1,
            mipmapped: false
        )
        dummyLeakDesc.usage = [.shaderRead]
        guard let dummyLeak = device.makeTexture(descriptor: dummyLeakDesc) else {
            throw RenderEngineError.textureAllocationFailed
        }
        var zeroPixel = [UInt16](repeating: 0, count: 4)
        dummyLeak.replace(
            region: MTLRegionMake2D(0, 0, 1, 1),
            mipmapLevel: 0,
            withBytes: &zeroPixel,
            bytesPerRow: 8
        )
        self.dummyLeakTexture = dummyLeak
    }

    /// Exact inscribed zoom factor `k <= 1` that keeps all 4 corners inside `[0, 1]^2` after rotating by `degrees`.
    public static func straightenInscribedScale(aspect: Double, degrees: Float) -> Double {
        let rad = abs(Double(degrees)) * Double.pi / 180.0
        guard rad > 1e-6 else { return 1.0 }
        let safeAspect = max(0.05, aspect)
        let maxAxisRatio = max(safeAspect, 1.0 / safeAspect)
        let denom = abs(cos(rad)) + maxAxisRatio * abs(sin(rad))
        return denom > 1e-6 ? min(1.0, 1.0 / denom) : 1.0
    }

    /// Computes the minimum uncropped `source` long-edge resolution needed so that after 90° rotation,
    /// auto-inscribed straighten zoom, and `(cropWidth, cropHeight)` cropping, the output still reaches `targetMaxLongEdge`
    /// without upscaling (`nil` means decode full native sensor resolution).
    public static func requiredSourceLongEdge(
        sourceWidth: Int,
        sourceHeight: Int,
        geometry: GeometrySettings,
        targetMaxLongEdge: Int?
    ) -> Int? {
        guard let targetEdge = targetMaxLongEdge else { return nil }
        let cropW = max(0.05, Double(geometry.cropWidth))
        let cropH = max(0.05, Double(geometry.cropHeight))
        guard sourceWidth > 0, sourceHeight > 0 else {
            let fallbackScale = min(cropW, cropH) * straightenInscribedScale(aspect: 1.5, degrees: geometry.straightenDegrees)
            return Int((Double(targetEdge) / max(0.05, fallbackScale)).rounded(.up))
        }

        let isSwapped = (geometry.rotationSteps90 % 2) != 0
        let rotW = Double(isSwapped ? sourceHeight : sourceWidth)
        let rotH = Double(isSwapped ? sourceWidth : sourceHeight)
        let rotAspect = rotW / max(1.0, rotH)
        let inscribe = straightenInscribedScale(aspect: rotAspect, degrees: geometry.straightenDegrees)

        let effectiveNativeLong = max(1.0, max(rotW * cropW, rotH * cropH) * inscribe)
        let nativeLong = Double(max(sourceWidth, sourceHeight))
        if Double(targetEdge) >= effectiveNativeLong {
            return nil
        }
        let needed = Int((nativeLong * Double(targetEdge) / effectiveNativeLong).rounded(.up))
        return needed >= Int(nativeLong) ? nil : max(targetEdge, needed)
    }

    public static func computeOutputDimensions(
        sourceWidth: Int,
        sourceHeight: Int,
        geometry: GeometrySettings,
        targetMaxLongEdge: Int? = nil
    ) -> (width: Int, height: Int) {
        let isSwapped = (geometry.rotationSteps90 % 2) != 0
        let rotW = Double(isSwapped ? sourceHeight : sourceWidth)
        let rotH = Double(isSwapped ? sourceWidth : sourceHeight)

        let cropW = max(0.05, Double(geometry.cropWidth))
        let cropH = max(0.05, Double(geometry.cropHeight))

        var outW = rotW * cropW
        var outH = rotH * cropH

        if let maxEdge = targetMaxLongEdge {
            let currentLong = max(outW, outH)
            if currentLong > 0 {
                let scale = min(1.0, Double(maxEdge) / currentLong)
                outW *= scale
                outH *= scale
            }
        }

        return (max(1, Int(outW.rounded())), max(1, Int(outH.rounded())))
    }

    /// Deterministic per-photo grain seed derived from the file name (FNV-1a 32-bit, non-zero)
    /// so preview, HQ display, and full-res exports of the same photo share an identical grain field
    /// while distinct frames on the light table never repeat the same grain pattern.
    public static func grainSeed(for url: URL) -> UInt32 {
        var hash: UInt32 = 2166136261
        for byte in url.lastPathComponent.utf8 {
            hash ^= UInt32(byte)
            hash &*= 16777619
        }
        return hash == 0 ? 1 : hash
    }

    public func render(
        source: MTLTexture,
        params: EditParameters,
        lut: LUT3D?,
        targetMaxLongEdge: Int? = nil,
        storageMode: MTLStorageMode = .shared,
        blindRecipe: BlindDevelopRecipe? = nil,
        grainPhysics: GrainPhysicsOptions = GrainPhysicsOptions(),
        generateMipmaps: Bool = false,
        grainSeed: UInt32 = 0
    ) throws -> MTLTexture {
        let dims = Self.computeOutputDimensions(
            sourceWidth: source.width,
            sourceHeight: source.height,
            geometry: params.geometry,
            targetMaxLongEdge: targetMaxLongEdge
        )

        let wantMipmaps = generateMipmaps && (dims.width > 1 || dims.height > 1)
        let outDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: dims.width,
            height: dims.height,
            mipmapped: wantMipmaps
        )
        outDesc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        outDesc.storageMode = storageMode

        guard let dstTexture = device.makeTexture(descriptor: outDesc) else {
            throw RenderEngineError.textureAllocationFailed
        }

        guard let cmdBuffer = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuffer.makeComputeCommandEncoder() else {
            throw RenderEngineError.commandBufferFailed
        }

        var workTextures: [MTLTexture] = []
        try encodePipeline(
            encoder: encoder,
            source: source,
            dstTexture: dstTexture,
            dims: dims,
            params: params,
            lut: lut,
            blindRecipe: blindRecipe,
            grainPhysics: grainPhysics,
            grainSeed: grainSeed,
            workTexProvider: { index in
                let workDesc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba16Float,
                    width: dims.width,
                    height: dims.height,
                    mipmapped: false
                )
                workDesc.usage = [.shaderRead, .shaderWrite]
                workDesc.storageMode = .private
                while workTextures.count <= index {
                    guard let t = self.device.makeTexture(descriptor: workDesc) else {
                        throw RenderEngineError.textureAllocationFailed
                    }
                    workTextures.append(t)
                }
                return workTextures[index]
            },
            glowTexProvider: { _, w, h in
                let desc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba16Float,
                    width: w,
                    height: h,
                    mipmapped: false
                )
                desc.usage = [.shaderRead, .shaderWrite]
                desc.storageMode = .private
                guard let t = self.device.makeTexture(descriptor: desc) else {
                    throw RenderEngineError.textureAllocationFailed
                }
                return t
            }
        )

        encoder.endEncoding()

        if dstTexture.mipmapLevelCount > 1, let blit = cmdBuffer.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: dstTexture)
            blit.endEncoding()
        }

        cmdBuffer.commit()
        cmdBuffer.waitUntilCompleted()

        if cmdBuffer.status != .completed {
            throw RenderEngineError.commandBufferFailed
        }

        return dstTexture
    }

    /// Asynchronous, texture-pooled interactive preview render with GPU-computed histogram.
    /// Does not block the caller thread; invokes `completion` from Metal's completion handler.
    public func renderPreviewAsync(
        source: MTLTexture,
        params: EditParameters,
        lut: LUT3D?,
        grainPhysics: GrainPhysicsOptions = GrainPhysicsOptions(),
        grainSeed: UInt32 = 0,
        completion: @escaping @Sendable (Result<(MTLTexture, HistogramData), Error>) -> Void
    ) {
        do {
            let dims = Self.computeOutputDimensions(
                sourceWidth: source.width,
                sourceHeight: source.height,
                geometry: params.geometry,
                targetMaxLongEdge: nil
            )

            let glowDims = Self.computeGlowDimensions(dims: dims)
            guard let histBuf = device.makeBuffer(length: histogramBufferLength, options: .storageModeShared) else {
                throw RenderEngineError.textureAllocationFailed
            }

            previewLock.lock()
            let usesSharedPool: Bool
            let dstTexture: MTLTexture
            let work0: MTLTexture
            let work1: MTLTexture
            let mistA: MTLTexture
            let mistB: MTLTexture
            let haloA: MTLTexture
            let haloB: MTLTexture
            do {
                if !isPreviewPoolInFlight {
                    usesSharedPool = true
                    isPreviewPoolInFlight = true
                    dstTexture = try nextPreviewOutputTexture(width: dims.width, height: dims.height)
                    work0 = try ensureScratchTexture(&previewWorkTex0, width: dims.width, height: dims.height)
                    work1 = try ensureScratchTexture(&previewWorkTex1, width: dims.width, height: dims.height)
                    mistA = try ensureScratchTexture(&previewMistA, width: glowDims.w, height: glowDims.h)
                    mistB = try ensureScratchTexture(&previewMistB, width: glowDims.w, height: glowDims.h)
                    haloA = try ensureScratchTexture(&previewHaloA, width: glowDims.w, height: glowDims.h)
                    haloB = try ensureScratchTexture(&previewHaloB, width: glowDims.w, height: glowDims.h)
                } else {
                    usesSharedPool = false
                    var tmpOut: MTLTexture?
                    var tw0: MTLTexture?, tw1: MTLTexture?
                    var tmA: MTLTexture?, tmB: MTLTexture?, thA: MTLTexture?, thB: MTLTexture?
                    let outDesc = MTLTextureDescriptor.texture2DDescriptor(
                        pixelFormat: .rgba16Float,
                        width: dims.width,
                        height: dims.height,
                        mipmapped: false
                    )
                    outDesc.usage = [.shaderRead, .shaderWrite, .renderTarget]
                    outDesc.storageMode = .private
                    tmpOut = device.makeTexture(descriptor: outDesc)
                    guard let out = tmpOut else { throw RenderEngineError.textureAllocationFailed }
                    dstTexture = out
                    work0 = try ensureScratchTexture(&tw0, width: dims.width, height: dims.height)
                    work1 = try ensureScratchTexture(&tw1, width: dims.width, height: dims.height)
                    mistA = try ensureScratchTexture(&tmA, width: glowDims.w, height: glowDims.h)
                    mistB = try ensureScratchTexture(&tmB, width: glowDims.w, height: glowDims.h)
                    haloA = try ensureScratchTexture(&thA, width: glowDims.w, height: glowDims.h)
                    haloB = try ensureScratchTexture(&thB, width: glowDims.w, height: glowDims.h)
                }
                previewLock.unlock()
            } catch {
                previewLock.unlock()
                throw error
            }

            let releasePoolIfNeeded: @Sendable () -> Void = { [weak self] in
                guard usesSharedPool, let self = self else { return }
                self.previewLock.lock()
                self.isPreviewPoolInFlight = false
                self.previewLock.unlock()
            }

            guard let cmdBuffer = commandQueue.makeCommandBuffer(),
                  let encoder = cmdBuffer.makeComputeCommandEncoder() else {
                releasePoolIfNeeded()
                throw RenderEngineError.commandBufferFailed
            }

            let workPool = [work0, work1]
            let glowPool = [mistA, mistB, haloA, haloB]

            do {
                try encodePipeline(
                    encoder: encoder,
                    source: source,
                    dstTexture: dstTexture,
                    dims: dims,
                    params: params,
                    lut: lut,
                    blindRecipe: nil,
                    grainPhysics: grainPhysics,
                    grainSeed: grainSeed,
                    workTexProvider: { idx in workPool[idx] },
                    glowTexProvider: { slot, _, _ in glowPool[slot] }
                )
            } catch {
                encoder.endEncoding()
                releasePoolIfNeeded()
                throw error
            }

            let gridW: UInt32 = 240
            let gridH: UInt32 = 160
            let bins = UInt32(histogramBins)
            var gridInfo = SIMD4<UInt32>(gridW, gridH, bins, 0)

            encoder.setComputePipelineState(histogramPipeline)
            encoder.setTexture(dstTexture, index: 0)
            encoder.setBuffer(histBuf, offset: 0, index: 0)
            encoder.setBytes(&gridInfo, length: MemoryLayout<SIMD4<UInt32>>.stride, index: 1)

            let histDispatch = Self.dispatchSizes(for: histogramPipeline, width: Int(gridW), height: Int(gridH))
            encoder.dispatchThreadgroups(histDispatch.groups, threadsPerThreadgroup: histDispatch.threadsPerGroup)

            encoder.endEncoding()

            let binCount = histogramBins
            let sampledTotal = Int(gridW * gridH)
            cmdBuffer.addCompletedHandler { buf in
                releasePoolIfNeeded()
                if buf.status != .completed {
                    completion(.failure(RenderEngineError.commandBufferFailed))
                    return
                }
                let hist = Self.parseHistogramBuffer(histBuf, bins: binCount, sampledTotal: sampledTotal)
                completion(.success((dstTexture, hist)))
            }

            cmdBuffer.commit()
        } catch {
            completion(.failure(error))
        }
    }

    private static func dispatchSizes(
        for pipeline: MTLComputePipelineState,
        width: Int,
        height: Int
    ) -> (groups: MTLSize, threadsPerGroup: MTLSize) {
        let maxThreads = max(1, pipeline.maxTotalThreadsPerThreadgroup)
        let w = max(1, min(pipeline.threadExecutionWidth, maxThreads))
        let h = max(1, maxThreads / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let groups = MTLSize(
            width: (width + w - 1) / w,
            height: (height + h - 1) / h,
            depth: 1
        )
        return (groups, threadsPerGroup)
    }

    private static func computeGlowDimensions(dims: (width: Int, height: Int)) -> (w: Int, h: Int) {
        let longEdge = max(dims.width, dims.height)
        let targetLong = min(512, max(16, longEdge / 2))
        let scale = Double(targetLong) / Double(max(1, longEdge))
        return (
            w: max(16, Int((Double(dims.width) * scale).rounded())),
            h: max(16, Int((Double(dims.height) * scale).rounded()))
        )
    }

    private func nextPreviewOutputTexture(width: Int, height: Int) throws -> MTLTexture {
        if previewOutputRing.count < 2 ||
            previewOutputRing[0].width != width ||
            previewOutputRing[0].height != height {
            previewOutputRing.removeAll(keepingCapacity: true)
            let desc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: width,
                height: height,
                mipmapped: false
            )
            desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
            desc.storageMode = .private
            for _ in 0..<2 {
                guard let tex = device.makeTexture(descriptor: desc) else {
                    throw RenderEngineError.textureAllocationFailed
                }
                previewOutputRing.append(tex)
            }
            previewRingIndex = 0
        }
        let tex = previewOutputRing[previewRingIndex]
        previewRingIndex = (previewRingIndex + 1) % previewOutputRing.count
        return tex
    }

    private func ensureScratchTexture(_ slot: inout MTLTexture?, width: Int, height: Int) throws -> MTLTexture {
        if let existing = slot, existing.width == width, existing.height == height {
            return existing
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: width,
            height: height,
            mipmapped: false
        )
        desc.usage = [.shaderRead, .shaderWrite]
        desc.storageMode = .private
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw RenderEngineError.textureAllocationFailed
        }
        slot = tex
        return tex
    }

    private static func normalizeHistogram(
        rBins: [Int],
        gBins: [Int],
        bBins: [Int],
        lBins: [Int],
        shadowClipCount: Int,
        hiClipCount: Int,
        sampledTotal: Int
    ) -> HistogramData {
        let bins = lBins.count
        let fullPeak = max(1, max(rBins.max() ?? 1, gBins.max() ?? 1, bBins.max() ?? 1, lBins.max() ?? 1))

        // Exclude outer ~4.5% shadow/highlight clipping walls from vertical auto-scale so dark silhouettes
        // or bright specular walls never squash midtones & highlights flat to the bottom axis.
        // Fall back to fullPeak when <5% of pixels fall inside the interior (e.g. uniform test frames).
        let edge = min(max(2, bins / 20), max(0, (bins - 4) / 2))
        var denom = Float(fullPeak)
        if bins > edge * 2 + 4 {
            var interiorLumaSum = 0
            var interiorCounts: [Int] = []
            interiorCounts.reserveCapacity((bins - edge * 2) * 4)
            for i in edge..<(bins - edge) {
                interiorLumaSum += lBins[i]
                interiorCounts.append(rBins[i])
                interiorCounts.append(gBins[i])
                interiorCounts.append(bBins[i])
                interiorCounts.append(lBins[i])
            }
            if interiorLumaSum >= max(1, sampledTotal / 20), !interiorCounts.isEmpty {
                interiorCounts.sort()
                let intMax = interiorCounts.last ?? 1
                let p98 = interiorCounts[Int(Double(interiorCounts.count - 1) * 0.98)]
                let robustPeak = min(Float(intMax), Float(max(p98, 1)) * 2.2)
                denom = max(1.0, min(Float(fullPeak), max(robustPeak, Float(intMax) * 0.35)))
            }
        }

        func norm(_ arr: [Int]) -> [Float] {
            arr.map { min(1.0, Float($0) / denom) }
        }

        return HistogramData(
            red: norm(rBins),
            green: norm(gBins),
            blue: norm(bBins),
            luma: norm(lBins),
            shadowClipped: Float(shadowClipCount) / Float(max(1, sampledTotal)) > 0.015,
            highlightClipped: Float(hiClipCount) / Float(max(1, sampledTotal)) > 0.015
        )
    }

    private static func parseHistogramBuffer(_ buffer: MTLBuffer, bins: Int, sampledTotal: Int) -> HistogramData {
        let ptr = buffer.contents().bindMemory(to: UInt32.self, capacity: bins * 4 + 2)
        var rBins = [Int](repeating: 0, count: bins)
        var gBins = [Int](repeating: 0, count: bins)
        var bBins = [Int](repeating: 0, count: bins)
        var lBins = [Int](repeating: 0, count: bins)

        for i in 0..<bins {
            rBins[i] = Int(ptr[i])
            gBins[i] = Int(ptr[bins + i])
            bBins[i] = Int(ptr[bins * 2 + i])
            lBins[i] = Int(ptr[bins * 3 + i])
        }
        let shadowClipCount = Int(ptr[bins * 4])
        let hiClipCount = Int(ptr[bins * 4 + 1])

        return normalizeHistogram(
            rBins: rBins,
            gBins: gBins,
            bBins: bBins,
            lBins: lBins,
            shadowClipCount: shadowClipCount,
            hiClipCount: hiClipCount,
            sampledTotal: sampledTotal
        )
    }

    private func encodePipeline(
        encoder: MTLComputeCommandEncoder,
        source: MTLTexture,
        dstTexture: MTLTexture,
        dims: (width: Int, height: Int),
        params: EditParameters,
        lut: LUT3D?,
        blindRecipe: BlindDevelopRecipe?,
        grainPhysics: GrainPhysicsOptions,
        grainSeed: UInt32,
        workTexProvider: (Int) throws -> MTLTexture,
        glowTexProvider: (Int, Int, Int) throws -> MTLTexture
    ) throws {
        let curveTex = try getOrBuildCurveTexture(curves: params.curves)
        let lutTex: MTLTexture
        if let lut = lut {
            lutTex = try getOrBuildLUTTexture(lut: lut)
        } else {
            lutTex = dummyLUTTexture
        }

        let straightenRad = params.geometry.straightenDegrees * Float.pi / 180.0
        let wbGain: SIMD4<Float>
        switch params.colorBalanceMode {
        case .cmy:
            let r = exp2(-params.filterC * 0.55)
            let g = exp2(-params.filterM * 0.55)
            let b = exp2(-params.filterY * 0.55)
            let lumaNorm = max(0.2, 0.2126 * r + 0.7152 * g + 0.0722 * b)
            wbGain = SIMD4<Float>(r / lumaNorm, g / lumaNorm, b / lumaNorm, 1.0)
        case .tempTint:
            let r = exp2(params.temperature * 0.65 + params.tint * 0.18)
            let g = exp2(-params.tint * 0.36)
            let b = exp2(-params.temperature * 0.65 + params.tint * 0.18)
            let lumaNorm = max(0.2, 0.2126 * r + 0.7152 * g + 0.0722 * b)
            wbGain = SIMD4<Float>(r / lumaNorm, g / lumaNorm, b / lumaNorm, 1.0)
        }

        let selectedStock = CuratedFilmCatalog.stock(for: params.filmLUT.selectedPresetID)
        let isBWStock = selectedStock?.category == .blackAndWhite
        let processCode: Float = selectedStock?.process.shaderCode ?? 0.0
        let effectiveLUTIntensity: Float = isBWStock ? 1.0 : params.filmLUT.intensity
        let lutModeFlag: Float = (lut == nil) ? 0.0 : (isBWStock ? 2.0 : 1.0)
        let stockExposureEV: Float = (lut == nil) ? 0.0 : ((selectedStock?.exposureBiasEV ?? 0.0) * effectiveLUTIntensity)
        let halationActive = params.halation.intensity > 0.001
        let hasOpticalPostPasses = (params.sharpness < -0.001)
            || (abs(params.clarity) > 0.001)
            || (params.mist > 0.001)
            || halationActive
        let grainActive = (params.grain.profile != .none) && (params.grain.intensity > 0.0001)
        let inlineGrainFlag: Float = (grainActive && !hasOpticalPostPasses) ? 1.0 : 0.0
        let grainSeedFloat: Float = grainSeed == 0 ? 0.0 : Float(grainSeed % 16_777_215) + 1.0

        var uniforms = ProcessUniforms(
            basic0: SIMD4<Float>(params.exposure, params.contrast, params.highlights, params.shadows),
            basic1: SIMD4<Float>(params.saturation, params.temperature, params.tint, straightenRad),
            split0: SIMD4<Float>(
                params.splitToning.shadowHue,
                params.splitToning.shadowSaturation,
                params.splitToning.highlightHue,
                params.splitToning.highlightSaturation
            ),
            split1: SIMD4<Float>(
                params.splitToning.balance,
                effectiveLUTIntensity,
                Float(lut?.size ?? 2),
                Float(params.filmLUT.inputSpace.shaderCode)
            ),
            lutMin: SIMD4<Float>(
                lut?.domainMin.x ?? 0,
                lut?.domainMin.y ?? 0,
                lut?.domainMin.z ?? 0,
                lutModeFlag
            ),
            lutMax: SIMD4<Float>(
                lut?.domainMax.x ?? 1,
                lut?.domainMax.y ?? 1,
                lut?.domainMax.z ?? 1,
                Float(params.geometry.rotationSteps90)
            ),
            grain0: SIMD4<Float>(
                params.grain.profile == .none ? 0.0 : params.grain.intensity,
                params.grain.size,
                params.grain.roughness,
                isBWStock ? 0.0 : params.grain.chromaAmount
            ),
            cropRect: SIMD4<Float>(
                params.geometry.cropX,
                params.geometry.cropY,
                params.geometry.cropWidth,
                params.geometry.cropHeight
            ),
            dimensions: SIMD4<Float>(
                Float(source.width),
                Float(source.height),
                Float(dims.width),
                Float(dims.height)
            ),
            wbGain: wbGain,
            grainPhysics: SIMD4<Float>(
                grainPhysics.enableMultiLayerNPS ? 1.0 : 0.0,
                grainPhysics.enableCrowdedEmulsions ? 1.0 : 0.0,
                grainPhysics.enableEmulsionMTF ? 1.0 : 0.0,
                grainPhysics.enableExposureCoupling ? 1.0 : 0.0
            ),
            optics0: SIMD4<Float>(
                params.fade,
                params.vignette,
                inlineGrainFlag,
                LightLeakEngine.emulsionKnee
            ),
            optics1: SIMD4<Float>(
                params.sharpness,
                (blindRecipe?.lightLeak.isActive == true) ? 1.0 : 0.0,
                LightLeakEngine.fieldMargin,
                Float((blindRecipe?.seed ?? 0) % 65521) + 1.0
            ),
            film0: SIMD4<Float>(
                processCode,
                grainSeedFloat,
                halationActive ? 1.0 : 0.0,
                stockExposureEV
            )
        )

        func runBlurPasses(texA: MTLTexture, texB: MTLTexture, width: Int, height: Int, radii: [Float]) {
            let blurDispatch = Self.dispatchSizes(for: halationBlurPipeline, width: width, height: height)
            encoder.setComputePipelineState(halationBlurPipeline)
            for radius in radii {
                var blurH = SIMD4<Float>(radius, 0, Float(width), Float(height))
                encoder.setTexture(texA, index: 0)
                encoder.setTexture(texB, index: 1)
                encoder.setBytes(&blurH, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(blurDispatch.groups, threadsPerThreadgroup: blurDispatch.threadsPerGroup)

                var blurV = SIMD4<Float>(0, radius, Float(width), Float(height))
                encoder.setTexture(texB, index: 0)
                encoder.setTexture(texA, index: 1)
                encoder.setBytes(&blurV, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(blurDispatch.groups, threadsPerThreadgroup: blurDispatch.threadsPerGroup)
            }
        }

        // Pre-pass: Physical 35mm Light-Leak Exposure Field (low-res canonical space -> smear -> 4-scale scattering PSF)
        var leakFieldTexture: MTLTexture = dummyLeakTexture
        if let recipe = blindRecipe, recipe.lightLeak.isActive {
            let srcLong = max(source.width, source.height)
            let srcShort = max(1, min(source.width, source.height))
            let canAspect = max(1.0, Float(srcLong) / Float(srcShort))
            let leakW = 512
            let leakH = max(64, Int((Double(leakW) / Double(canAspect)).rounded()))

            func makeLeakScratch() throws -> MTLTexture {
                let desc = MTLTextureDescriptor.texture2DDescriptor(
                    pixelFormat: .rgba16Float,
                    width: leakW,
                    height: leakH,
                    mipmapped: false
                )
                desc.usage = [.shaderRead, .shaderWrite]
                desc.storageMode = .private
                guard let t = device.makeTexture(descriptor: desc) else {
                    throw RenderEngineError.textureAllocationFailed
                }
                return t
            }

            var leakRun = try makeLeakScratch()
            var leakTmp = try makeLeakScratch()
            let leakAccA = try makeLeakScratch()
            let leakAccB = try makeLeakScratch()

            var leakUniforms = recipe.lightLeak.toGPU(isBW: isBWStock, aspect: canAspect)
            var leakDims = SIMD4<Float>(Float(leakW), Float(leakH), 0, 0)

            // 1. Render raw aperture / camera-chamber exposure field
            let leakRenderDispatch = Self.dispatchSizes(for: lightLeakRenderPipeline, width: leakW, height: leakH)
            encoder.setComputePipelineState(lightLeakRenderPipeline)
            encoder.setTexture(leakRun, index: 0)
            encoder.setBytes(&leakUniforms, length: MemoryLayout<LightLeakFieldGPU>.stride, index: 0)
            encoder.setBytes(&leakDims, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.dispatchThreadgroups(leakRenderDispatch.groups, threadsPerThreadgroup: leakRenderDispatch.threadsPerGroup)

            // 2. Optional 1D film-advance smear along transport axis
            if recipe.lightLeak.hasSmear {
                let leakSmearDispatch = Self.dispatchSizes(for: lightLeakSmearPipeline, width: leakW, height: leakH)
                encoder.setComputePipelineState(lightLeakSmearPipeline)
                encoder.setTexture(leakRun, index: 0)
                encoder.setTexture(leakTmp, index: 1)
                encoder.setBytes(&leakUniforms, length: MemoryLayout<LightLeakFieldGPU>.stride, index: 0)
                encoder.setBytes(&leakDims, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                encoder.dispatchThreadgroups(leakSmearDispatch.groups, threadsPerThreadgroup: leakSmearDispatch.threadsPerGroup)
                swap(&leakRun, &leakTmp)
            }

            // 3. Multi-scale optical scattering PSF (4 cascaded Nyquist-safe blur scales)
            let bScale = max(0.35, recipe.lightLeak.blurScale)
            let psfW = recipe.lightLeak.psfWeights
            let leakAccDispatch = Self.dispatchSizes(for: lightLeakAccumulatePipeline, width: leakW, height: leakH)

            func accumulateLeak(accIn: MTLTexture, src: MTLTexture, accOut: MTLTexture, weight: Float, clear: Bool) {
                var accParams = SIMD4<Float>(weight, clear ? 1.0 : 0.0, Float(leakW), Float(leakH))
                encoder.setComputePipelineState(lightLeakAccumulatePipeline)
                encoder.setTexture(accIn, index: 0)
                encoder.setTexture(src, index: 1)
                encoder.setTexture(accOut, index: 2)
                encoder.setBytes(&accParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(leakAccDispatch.groups, threadsPerThreadgroup: leakAccDispatch.threadsPerGroup)
            }

            runBlurPasses(texA: leakRun, texB: leakTmp, width: leakW, height: leakH, radii: [0.65 * bScale])
            accumulateLeak(accIn: leakRun, src: leakRun, accOut: leakAccA, weight: psfW.x, clear: true)

            runBlurPasses(texA: leakRun, texB: leakTmp, width: leakW, height: leakH, radii: [1.55 * bScale])
            accumulateLeak(accIn: leakAccA, src: leakRun, accOut: leakAccB, weight: psfW.y, clear: false)

            runBlurPasses(texA: leakRun, texB: leakTmp, width: leakW, height: leakH, radii: [2.35 * bScale, 2.35 * bScale])
            accumulateLeak(accIn: leakAccB, src: leakRun, accOut: leakAccA, weight: psfW.z, clear: false)

            runBlurPasses(texA: leakRun, texB: leakTmp, width: leakW, height: leakH, radii: [4.10 * bScale, 4.10 * bScale])
            accumulateLeak(accIn: leakAccA, src: leakRun, accOut: leakAccB, weight: psfW.w, clear: false)

            leakFieldTexture = leakAccB
        }

        enum PostPass {
            case desharpen, clarity, mist, halation, grain, blind
        }

        var activePasses: [PostPass] = []
        if params.sharpness < -0.001 { activePasses.append(.desharpen) }
        if abs(params.clarity) > 0.001 { activePasses.append(.clarity) }
        if params.mist > 0.001 { activePasses.append(.mist) }
        if params.halation.intensity > 0.001 { activePasses.append(.halation) }
        if grainActive && hasOpticalPostPasses { activePasses.append(.grain) }
        if let r = blindRecipe,
           (r.unevenStrength > 0.001 || r.dustCount > 0 || r.fiberCount > 0 || r.scratchCount > 0 || r.remjetStrength > 0.001) {
            activePasses.append(.blind)
        }

        let processTarget: MTLTexture
        if activePasses.isEmpty {
            processTarget = dstTexture
        } else {
            processTarget = try workTexProvider(0)
        }

        let processDispatch = Self.dispatchSizes(for: computePipeline, width: dims.width, height: dims.height)
        encoder.setComputePipelineState(computePipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(processTarget, index: 1)
        encoder.setTexture(curveTex, index: 2)
        encoder.setTexture(lutTex, index: 3)
        encoder.setTexture(leakFieldTexture, index: 4)
        encoder.setBytes(&uniforms, length: MemoryLayout<ProcessUniforms>.stride, index: 0)

        encoder.dispatchThreadgroups(processDispatch.groups, threadsPerThreadgroup: processDispatch.threadsPerGroup)

        let glowDims = Self.computeGlowDimensions(dims: dims)

        var currentInput = processTarget
        for (idx, pass) in activePasses.enumerated() {
            let isLast = (idx == activePasses.count - 1)
            let target: MTLTexture = isLast ? dstTexture : try workTexProvider((idx + 1) % 2)

            switch pass {
            case .desharpen:
                let t = max(0.0, min(1.0, -params.sharpness))
                let resScale = Float(max(dims.width, dims.height)) / 2048.0
                let targetSigma = max(0.35, resScale * t * 1.65)
                let passUnitSigma: Float = 1.45
                var remainingVar = targetSigma * targetSigma
                var radii: [Float] = []
                var maxStep: Float = 1.05
                while remainingVar > 0.04 && radii.count < 4 {
                    let idealR = sqrt(remainingVar) / passUnitSigma
                    let r = min(idealR, maxStep)
                    radii.append(r)
                    let passSigma = r * passUnitSigma
                    remainingVar -= passSigma * passSigma
                    maxStep *= 2.0
                }
                let midTex: MTLTexture = (target === dstTexture) ? try workTexProvider(1) : dstTexture
                let blurDispatch = Self.dispatchSizes(for: halationBlurPipeline, width: dims.width, height: dims.height)
                encoder.setComputePipelineState(halationBlurPipeline)
                for (pIdx, radius) in radii.enumerated() {
                    let passSrc = (pIdx == 0) ? currentInput : target
                    var blurH = SIMD4<Float>(radius, 0, Float(dims.width), Float(dims.height))
                    encoder.setTexture(passSrc, index: 0)
                    encoder.setTexture(midTex, index: 1)
                    encoder.setBytes(&blurH, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    encoder.dispatchThreadgroups(blurDispatch.groups, threadsPerThreadgroup: blurDispatch.threadsPerGroup)

                    var blurV = SIMD4<Float>(0, radius, Float(dims.width), Float(dims.height))
                    encoder.setTexture(midTex, index: 0)
                    encoder.setTexture(target, index: 1)
                    encoder.setBytes(&blurV, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    encoder.dispatchThreadgroups(blurDispatch.groups, threadsPerThreadgroup: blurDispatch.threadsPerGroup)
                }

            case .clarity:
                let clarW = glowDims.w
                let clarH = glowDims.h
                let clarA = try glowTexProvider(0, clarW, clarH)
                let clarB = try glowTexProvider(1, clarW, clarH)

                let prepDispatch = Self.dispatchSizes(for: clarityPreparePipeline, width: clarW, height: clarH)
                var prepParams = SIMD4<Float>(Float(clarW), Float(clarH), 0, 0)
                encoder.setComputePipelineState(clarityPreparePipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(clarA, index: 1)
                encoder.setBytes(&prepParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(prepDispatch.groups, threadsPerThreadgroup: prepDispatch.threadsPerGroup)

                runBlurPasses(texA: clarA, texB: clarB, width: clarW, height: clarH, radii: [1.4, 2.8])

                let abDispatch = Self.dispatchSizes(for: clarityABPipeline, width: clarW, height: clarH)
                let clarityEps: Float = params.clarity >= 0 ? 0.0055 : 0.0095
                var abParams = SIMD4<Float>(clarityEps, Float(clarW), Float(clarH), 0)
                encoder.setComputePipelineState(clarityABPipeline)
                encoder.setTexture(clarA, index: 0)
                encoder.setTexture(clarB, index: 1)
                encoder.setBytes(&abParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(abDispatch.groups, threadsPerThreadgroup: abDispatch.threadsPerGroup)

                runBlurPasses(texA: clarB, texB: clarA, width: clarW, height: clarH, radii: [1.4, 2.8])

                let compDispatch = Self.dispatchSizes(for: clarityCompositePipeline, width: dims.width, height: dims.height)
                var compParams = SIMD4<Float>(params.clarity, Float(dims.width), Float(dims.height), 0)
                encoder.setComputePipelineState(clarityCompositePipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(clarB, index: 1)
                encoder.setTexture(target, index: 2)
                encoder.setBytes(&compParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(compDispatch.groups, threadsPerThreadgroup: compDispatch.threadsPerGroup)

            case .mist:
                let mistW = glowDims.w
                let mistH = glowDims.h
                let mistA = try glowTexProvider(0, mistW, mistH)
                let mistB = try glowTexProvider(1, mistW, mistH)

                let mistExtractDispatch = Self.dispatchSizes(for: halationExtractPipeline, width: mistW, height: mistH)
                var mistExtract = SIMD4<Float>(0.28, Float(mistW), Float(mistH), isBWStock ? 4.0 : 3.0)
                encoder.setComputePipelineState(halationExtractPipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(mistA, index: 1)
                encoder.setBytes(&mistExtract, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(mistExtractDispatch.groups, threadsPerThreadgroup: mistExtractDispatch.threadsPerGroup)

                runBlurPasses(texA: mistA, texB: mistB, width: mistW, height: mistH, radii: [1.6, 3.2])

                let mistCompDispatch = Self.dispatchSizes(for: halationCompositePipeline, width: dims.width, height: dims.height)
                var mistComp = SIMD4<Float>(params.mist * 0.55, Float(dims.width), Float(dims.height), halationActive ? 1.0 : 0.0)
                encoder.setComputePipelineState(halationCompositePipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(mistA, index: 1)
                encoder.setTexture(target, index: 2)
                encoder.setBytes(&mistComp, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(mistCompDispatch.groups, threadsPerThreadgroup: mistCompDispatch.threadsPerGroup)

            case .halation:
                let haloW = glowDims.w
                let haloH = glowDims.h
                let haloA = try glowTexProvider(2, haloW, haloH)
                let haloB = try glowTexProvider(3, haloW, haloH)

                let haloExtractDispatch = Self.dispatchSizes(for: halationExtractPipeline, width: haloW, height: haloH)
                let modeCode: Float = isBWStock ? 2.0 : (params.halation.mode == .bloom ? 1.0 : 0.0)
                var extractParams = SIMD4<Float>(params.halation.threshold, Float(haloW), Float(haloH), modeCode)
                encoder.setComputePipelineState(halationExtractPipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(haloA, index: 1)
                encoder.setBytes(&extractParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(haloExtractDispatch.groups, threadsPerThreadgroup: haloExtractDispatch.threadsPerGroup)

                let r = max(0.5, params.halation.radius)
                runBlurPasses(texA: haloA, texB: haloB, width: haloW, height: haloH, radii: [r * 0.65, r * 1.25])

                let haloCompDispatch = Self.dispatchSizes(for: halationCompositePipeline, width: dims.width, height: dims.height)
                var compParams = SIMD4<Float>(params.halation.intensity, Float(dims.width), Float(dims.height), 0)
                encoder.setComputePipelineState(halationCompositePipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(haloA, index: 1)
                encoder.setTexture(target, index: 2)
                encoder.setBytes(&compParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(haloCompDispatch.groups, threadsPerThreadgroup: haloCompDispatch.threadsPerGroup)

            case .grain:
                let grainDispatch = Self.dispatchSizes(for: filmGrainPipeline, width: dims.width, height: dims.height)
                encoder.setComputePipelineState(filmGrainPipeline)
                encoder.setTexture(currentInput, index: 0)
                encoder.setTexture(target, index: 1)
                encoder.setBytes(&uniforms, length: MemoryLayout<ProcessUniforms>.stride, index: 0)
                encoder.dispatchThreadgroups(grainDispatch.groups, threadsPerThreadgroup: grainDispatch.threadsPerGroup)

            case .blind:
                if let recipe = blindRecipe {
                    let seedFloat = Float(recipe.seed % 65521) + 1.0
                    var blindUniforms = BlindUniforms(
                        meta: SIMD4<Float>(seedFloat, Float(dims.width), Float(dims.height), isBWStock ? 1.0 : 0.0),
                        leak0: SIMD4<Float>(recipe.leakIntensity, recipe.remjetStrength, Float(recipe.remjetEdge), recipe.remjetSpan),
                        leak1: SIMD4<Float>(0, 0, recipe.dustScale, recipe.dustOpacity),
                        leakColor: SIMD4<Float>(0, 0, 0, recipe.unevenStrength),
                        leakColor2: SIMD4<Float>(0, 0, 0, recipe.dustBrightRatio),
                        uneven0: SIMD4<Float>(Float(recipe.unevenStyle), recipe.unevenFreq, recipe.unevenAngle, recipe.fiberLengthScale),
                        misc: SIMD4<Float>(Float(recipe.dustCount), Float(recipe.fiberCount), recipe.fiberOpacity, Float(recipe.scratchCount)),
                        scratch0: SIMD4<Float>(recipe.scratchIntensity, recipe.scratchHorizontal ? 1.0 : 0.0, processCode, recipe.isCinemaGateScratch ? 1.0 : 0.0)
                    )
                    let blindDispatch = Self.dispatchSizes(for: blindDevelopPipeline, width: dims.width, height: dims.height)
                    encoder.setComputePipelineState(blindDevelopPipeline)
                    encoder.setTexture(currentInput, index: 0)
                    encoder.setTexture(target, index: 1)
                    encoder.setBytes(&blindUniforms, length: MemoryLayout<BlindUniforms>.stride, index: 0)
                    encoder.dispatchThreadgroups(blindDispatch.groups, threadsPerThreadgroup: blindDispatch.threadsPerGroup)
                }
            }

            currentInput = target
        }
    }

    // MARK: - Texture Caches

    private func getOrBuildCurveTexture(curves: ToneCurves) throws -> MTLTexture {
        cacheLock.lock()
        if let cached = cachedCurveTexture, cachedCurves == curves {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let resolution = 1024
        let baked = SplineCurve.bake(curves: curves, resolution: resolution)

        let desc = MTLTextureDescriptor()
        desc.textureType = .type1D
        desc.pixelFormat = .rgba32Float
        desc.width = resolution
        desc.usage = [.shaderRead]
        guard let tex = device.makeTexture(descriptor: desc) else {
            throw RenderEngineError.textureAllocationFailed
        }

        baked.withUnsafeBytes { ptr in
            tex.replace(
                region: MTLRegionMake1D(0, resolution),
                mipmapLevel: 0,
                withBytes: ptr.baseAddress!,
                bytesPerRow: resolution * MemoryLayout<SIMD4<Float>>.stride
            )
        }

        cacheLock.lock()
        cachedCurveTexture = tex
        cachedCurves = curves
        cacheLock.unlock()
        return tex
    }

    private func getOrBuildLUTTexture(lut: LUT3D) throws -> MTLTexture {
        cacheLock.lock()
        if let cached = cachedLUTTexture,
           cachedLUTID == lut.cacheID {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let n = lut.size
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba32Float
        desc.width = n
        desc.height = n
        desc.depth = n
        desc.usage = [.shaderRead]

        guard let tex = device.makeTexture(descriptor: desc) else {
            throw RenderEngineError.textureAllocationFailed
        }

        let stride = MemoryLayout<SIMD4<Float>>.stride
        lut.data.withUnsafeBytes { ptr in
            tex.replace(
                region: MTLRegionMake3D(0, 0, 0, n, n, n),
                mipmapLevel: 0,
                slice: 0,
                withBytes: ptr.baseAddress!,
                bytesPerRow: n * stride,
                bytesPerImage: n * n * stride
            )
        }

        cacheLock.lock()
        cachedLUTTexture = tex
        cachedLUTID = lut.cacheID
        cacheLock.unlock()
        return tex
    }

    // MARK: - Real-Time Histogram

    public func computeHistogram(from texture: MTLTexture, bins: Int = 128) -> HistogramData {
        guard texture.storageMode == .shared, texture.pixelFormat == .rgba16Float else {
            return .empty
        }
        let w = texture.width
        let h = texture.height
        let totalPixels = w * h
        guard totalPixels > 0 else { return .empty }

        var pixels = [UInt16](repeating: 0, count: totalPixels * 4)
        texture.getBytes(
            &pixels,
            bytesPerRow: w * 8,
            from: MTLRegionMake2D(0, 0, w, h),
            mipmapLevel: 0
        )

        var rBins = [Int](repeating: 0, count: bins)
        var gBins = [Int](repeating: 0, count: bins)
        var bBins = [Int](repeating: 0, count: bins)
        var lBins = [Int](repeating: 0, count: bins)

        // Stride to sample ~40,000 pixels for smooth 128-bin curves with instant responsiveness
        let pixelStride = max(1, totalPixels / 40000)
        let maxIdx = bins - 1
        var sampled = 0
        var shadowClipCount = 0
        var hiClipCount = 0

        for p in stride(from: 0, to: totalPixels, by: pixelStride) {
            let base = p * 4
            let r = max(0, min(1, Float(Float16(bitPattern: pixels[base]))))
            let g = max(0, min(1, Float(Float16(bitPattern: pixels[base + 1]))))
            let b = max(0, min(1, Float(Float16(bitPattern: pixels[base + 2]))))
            let l = 0.2126 * r + 0.7152 * g + 0.0722 * b

            rBins[min(maxIdx, Int(r * Float(bins)))] += 1
            gBins[min(maxIdx, Int(g * Float(bins)))] += 1
            bBins[min(maxIdx, Int(b * Float(bins)))] += 1
            lBins[min(maxIdx, Int(l * Float(bins)))] += 1

            if l <= 0.005 { shadowClipCount += 1 }
            if l >= 0.995 { hiClipCount += 1 }
            sampled += 1
        }

        return Self.normalizeHistogram(
            rBins: rBins,
            gBins: gBins,
            bBins: bBins,
            lBins: lBins,
            shadowClipCount: shadowClipCount,
            hiClipCount: hiClipCount,
            sampledTotal: sampled
        )
    }
}
