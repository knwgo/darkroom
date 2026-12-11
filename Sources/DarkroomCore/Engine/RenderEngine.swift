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
        red: [Float](repeating: 0, count: 64),
        green: [Float](repeating: 0, count: 64),
        blue: [Float](repeating: 0, count: 64),
        luma: [Float](repeating: 0, count: 64),
        shadowClipped: false,
        highlightClipped: false
    )
}

public final class RenderEngine: @unchecked Sendable {
    public let device: MTLDevice
    public let commandQueue: MTLCommandQueue
    public let ciContext: CIContext
    public let computePipeline: MTLComputePipelineState
    public let halationExtractPipeline: MTLComputePipelineState
    public let halationBlurPipeline: MTLComputePipelineState
    public let halationCompositePipeline: MTLComputePipelineState
    public let blindDevelopPipeline: MTLComputePipelineState
    public let displayPipeline: MTLRenderPipelineState

    private let dummyLUTTexture: MTLTexture
    private var cachedCurveTexture: MTLTexture?
    private var cachedCurves: ToneCurves?

    private var cachedLUTTexture: MTLTexture?
    private var cachedLUTTitle: String?
    private var cachedLUTSize: Int = 0

    public init() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else {
            throw RenderEngineError.metalUnavailable
        }
        self.device = device
        self.commandQueue = queue
        self.ciContext = CIContext(mtlDevice: device, options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false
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
              let blindFn = library.makeFunction(name: "blind_develop_apply") else {
            throw RenderEngineError.pipelineCreationFailed("Missing compute kernels")
        }
        do {
            self.computePipeline = try device.makeComputePipelineState(function: processFn)
            self.halationExtractPipeline = try device.makeComputePipelineState(function: extractFn)
            self.halationBlurPipeline = try device.makeComputePipelineState(function: blurFn)
            self.halationCompositePipeline = try device.makeComputePipelineState(function: compFn)
            self.blindDevelopPipeline = try device.makeComputePipelineState(function: blindFn)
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

    public func render(
        source: MTLTexture,
        params: EditParameters,
        lut: LUT3D?,
        targetMaxLongEdge: Int? = nil,
        storageMode: MTLStorageMode = .shared,
        blindRecipe: BlindDevelopRecipe? = nil,
        grainPhysics: GrainPhysicsOptions = GrainPhysicsOptions()
    ) throws -> MTLTexture {
        let dims = Self.computeOutputDimensions(
            sourceWidth: source.width,
            sourceHeight: source.height,
            geometry: params.geometry,
            targetMaxLongEdge: targetMaxLongEdge
        )

        let outDesc = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba16Float,
            width: dims.width,
            height: dims.height,
            mipmapped: false
        )
        outDesc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        outDesc.storageMode = storageMode

        guard let dstTexture = device.makeTexture(descriptor: outDesc) else {
            throw RenderEngineError.textureAllocationFailed
        }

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
                params.filmLUT.intensity,
                Float(lut?.size ?? 2),
                Float(params.filmLUT.inputSpace.shaderCode)
            ),
            lutMin: SIMD4<Float>(
                lut?.domainMin.x ?? 0,
                lut?.domainMin.y ?? 0,
                lut?.domainMin.z ?? 0,
                lut != nil ? 1.0 : 0.0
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
                (CuratedFilmCatalog.stock(for: params.filmLUT.selectedPresetID)?.category == .blackAndWhite) ? 0.0 : params.grain.chromaAmount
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
                params.mist,
                params.clarity
            ),
            optics1: SIMD4<Float>(
                params.sharpness,
                0.0,
                0.0,
                0.0
            )
        )

        guard let cmdBuffer = commandQueue.makeCommandBuffer(),
              let encoder = cmdBuffer.makeComputeCommandEncoder() else {
            throw RenderEngineError.commandBufferFailed
        }

        let useMist = params.mist > 0.001
        let useHalation = params.halation.intensity > 0.001
        let useBlind = blindRecipe != nil

        func makePrivateWorkTex() throws -> MTLTexture {
            let workDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: dims.width,
                height: dims.height,
                mipmapped: false
            )
            workDesc.usage = [.shaderRead, .shaderWrite]
            workDesc.storageMode = .private
            guard let t = device.makeTexture(descriptor: workDesc) else {
                throw RenderEngineError.textureAllocationFailed
            }
            return t
        }

        let blindInputTex: MTLTexture? = useBlind ? try makePrivateWorkTex() : nil
        let postHalationTarget = blindInputTex ?? dstTexture
        let halationInputTex: MTLTexture? = useHalation ? try makePrivateWorkTex() : nil
        let postMistTarget = halationInputTex ?? postHalationTarget
        let processTarget: MTLTexture = useMist ? try makePrivateWorkTex() : postMistTarget

        encoder.setComputePipelineState(computePipeline)
        encoder.setTexture(source, index: 0)
        encoder.setTexture(processTarget, index: 1)
        encoder.setTexture(curveTex, index: 2)
        encoder.setTexture(lutTex, index: 3)
        encoder.setBytes(&uniforms, length: MemoryLayout<ProcessUniforms>.stride, index: 0)

        let w = computePipeline.threadExecutionWidth
        let h = max(1, computePipeline.maxTotalThreadsPerThreadgroup / w)
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadgroups = MTLSize(
            width: (dims.width + w - 1) / w,
            height: (dims.height + h - 1) / h,
            depth: 1
        )

        encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)

        let isBWStock = CuratedFilmCatalog.stock(for: params.filmLUT.selectedPresetID)?.category == .blackAndWhite

        // Resolution-independent glow working dimensions (capped at 512px long edge)
        // so 2048px live preview, full-res HQ, and JPEG export share identical optical spread.
        func makeGlowDimensions() -> (w: Int, h: Int) {
            let longEdge = max(dims.width, dims.height)
            let targetLong = min(512, max(16, longEdge / 2))
            let scale = Double(targetLong) / Double(max(1, longEdge))
            return (
                w: max(16, Int((Double(dims.width) * scale).rounded())),
                h: max(16, Int((Double(dims.height) * scale).rounded()))
            )
        }

        if useMist {
            let glowDims = makeGlowDimensions()
            let mistW = glowDims.w
            let mistH = glowDims.h
            let mistDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: mistW,
                height: mistH,
                mipmapped: false
            )
            mistDesc.usage = [.shaderRead, .shaderWrite]
            mistDesc.storageMode = .private
            guard let mistA = device.makeTexture(descriptor: mistDesc),
                  let mistB = device.makeTexture(descriptor: mistDesc) else {
                throw RenderEngineError.textureAllocationFailed
            }

            let mistGroups = MTLSize(
                width: (mistW + w - 1) / w,
                height: (mistH + h - 1) / h,
                depth: 1
            )

            // 1. Extract broad highlight veil
            var mistExtract = SIMD4<Float>(0.28, Float(mistW), Float(mistH), isBWStock ? 4.0 : 3.0)
            encoder.setComputePipelineState(halationExtractPipeline)
            encoder.setTexture(processTarget, index: 0)
            encoder.setTexture(mistA, index: 1)
            encoder.setBytes(&mistExtract, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.dispatchThreadgroups(mistGroups, threadsPerThreadgroup: threadsPerGroup)

            // 2. Cascaded separable Gaussian blur (smooth optical diffusion, zero ghosting)
            encoder.setComputePipelineState(halationBlurPipeline)
            for radius: Float in [1.6, 3.2] {
                var blurH = SIMD4<Float>(radius, 0, Float(mistW), Float(mistH))
                encoder.setTexture(mistA, index: 0)
                encoder.setTexture(mistB, index: 1)
                encoder.setBytes(&blurH, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(mistGroups, threadsPerThreadgroup: threadsPerGroup)

                var blurV = SIMD4<Float>(0, radius, Float(mistW), Float(mistH))
                encoder.setTexture(mistB, index: 0)
                encoder.setTexture(mistA, index: 1)
                encoder.setBytes(&blurV, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(mistGroups, threadsPerThreadgroup: threadsPerGroup)
            }

            // 3. Soft screen composite onto postMistTarget
            var mistComp = SIMD4<Float>(params.mist * 0.55, Float(dims.width), Float(dims.height), 0)
            encoder.setComputePipelineState(halationCompositePipeline)
            encoder.setTexture(processTarget, index: 0)
            encoder.setTexture(mistA, index: 1)
            encoder.setTexture(postMistTarget, index: 2)
            encoder.setBytes(&mistComp, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        }

        if useHalation {
            let glowDims = makeGlowDimensions()
            let haloW = glowDims.w
            let haloH = glowDims.h
            let haloDesc = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba16Float,
                width: haloW,
                height: haloH,
                mipmapped: false
            )
            haloDesc.usage = [.shaderRead, .shaderWrite]
            haloDesc.storageMode = .private
            guard let haloA = device.makeTexture(descriptor: haloDesc),
                  let haloB = device.makeTexture(descriptor: haloDesc) else {
                throw RenderEngineError.textureAllocationFailed
            }

            let haloGroups = MTLSize(
                width: (haloW + w - 1) / w,
                height: (haloH + h - 1) / h,
                depth: 1
            )

            // 1. Extract bright highlights
            let modeCode: Float = isBWStock ? 2.0 : (params.halation.mode == .bloom ? 1.0 : 0.0)
            var extractParams = SIMD4<Float>(params.halation.threshold, Float(haloW), Float(haloH), modeCode)
            encoder.setComputePipelineState(halationExtractPipeline)
            encoder.setTexture(postMistTarget, index: 0)
            encoder.setTexture(haloA, index: 1)
            encoder.setBytes(&extractParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.dispatchThreadgroups(haloGroups, threadsPerThreadgroup: threadsPerGroup)

            // 2. Cascaded 2-stage separable Gaussian blur (smooth wide-spread halation, zero ghosting)
            let r = max(0.5, params.halation.radius)
            encoder.setComputePipelineState(halationBlurPipeline)
            for passScale: Float in [0.65, 1.25] {
                let passRadius = r * passScale
                var blurH = SIMD4<Float>(passRadius, 0, Float(haloW), Float(haloH))
                encoder.setTexture(haloA, index: 0)
                encoder.setTexture(haloB, index: 1)
                encoder.setBytes(&blurH, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(haloGroups, threadsPerThreadgroup: threadsPerGroup)

                var blurV = SIMD4<Float>(0, passRadius, Float(haloW), Float(haloH))
                encoder.setTexture(haloB, index: 0)
                encoder.setTexture(haloA, index: 1)
                encoder.setBytes(&blurV, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.dispatchThreadgroups(haloGroups, threadsPerThreadgroup: threadsPerGroup)
            }

            // 4. Composite onto postHalationTarget
            var compParams = SIMD4<Float>(params.halation.intensity, Float(dims.width), Float(dims.height), 0)
            encoder.setComputePipelineState(halationCompositePipeline)
            encoder.setTexture(postMistTarget, index: 0)
            encoder.setTexture(haloA, index: 1)
            encoder.setTexture(postHalationTarget, index: 2)
            encoder.setBytes(&compParams, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        }

        if let recipe = blindRecipe, let inputTex = blindInputTex {
            let isBWStock = CuratedFilmCatalog.stock(for: params.filmLUT.selectedPresetID)?.category == .blackAndWhite
            let seedFloat = Float(recipe.seed % 65521) + 1.0
            var blindUniforms = BlindUniforms(
                meta: SIMD4<Float>(seedFloat, Float(dims.width), Float(dims.height), isBWStock ? 1.0 : 0.0),
                leak0: SIMD4<Float>(recipe.leakIntensity, Float(recipe.leakEdge), recipe.leakPos, recipe.leakSpread),
                leak1: SIMD4<Float>(Float(recipe.leakStyle), recipe.leakAngle, recipe.dustScale, recipe.dustOpacity),
                leakColor: SIMD4<Float>(recipe.leakColor.x, recipe.leakColor.y, recipe.leakColor.z, recipe.unevenStrength),
                leakColor2: SIMD4<Float>(recipe.leakColor2.x, recipe.leakColor2.y, recipe.leakColor2.z, recipe.dustBrightRatio),
                uneven0: SIMD4<Float>(Float(recipe.unevenStyle), recipe.unevenFreq, recipe.unevenAngle, recipe.fiberLengthScale),
                misc: SIMD4<Float>(Float(recipe.dustCount), Float(recipe.fiberCount), recipe.fiberOpacity, Float(recipe.scratchCount)),
                scratch0: SIMD4<Float>(recipe.scratchIntensity, recipe.scratchHorizontal ? 1.0 : 0.0, 0, 0)
            )
            encoder.setComputePipelineState(blindDevelopPipeline)
            encoder.setTexture(inputTex, index: 0)
            encoder.setTexture(dstTexture, index: 1)
            encoder.setBytes(&blindUniforms, length: MemoryLayout<BlindUniforms>.stride, index: 0)
            encoder.dispatchThreadgroups(threadgroups, threadsPerThreadgroup: threadsPerGroup)
        }

        encoder.endEncoding()

        cmdBuffer.commit()
        cmdBuffer.waitUntilCompleted()

        if cmdBuffer.status != .completed {
            throw RenderEngineError.commandBufferFailed
        }

        return dstTexture
    }

    // MARK: - Texture Caches

    private func getOrBuildCurveTexture(curves: ToneCurves) throws -> MTLTexture {
        if let cached = cachedCurveTexture, cachedCurves == curves {
            return cached
        }
        let resolution = 1024
        let baked = SplineCurve.bake(curves: curves, resolution: resolution)

        let tex: MTLTexture
        if let existing = cachedCurveTexture {
            tex = existing
        } else {
            let desc = MTLTextureDescriptor()
            desc.textureType = .type1D
            desc.pixelFormat = .rgba32Float
            desc.width = resolution
            desc.usage = [.shaderRead]
            guard let created = device.makeTexture(descriptor: desc) else {
                throw RenderEngineError.textureAllocationFailed
            }
            tex = created
        }

        baked.withUnsafeBytes { ptr in
            tex.replace(
                region: MTLRegionMake1D(0, resolution),
                mipmapLevel: 0,
                withBytes: ptr.baseAddress!,
                bytesPerRow: resolution * MemoryLayout<SIMD4<Float>>.stride
            )
        }
        cachedCurveTexture = tex
        cachedCurves = curves
        return tex
    }

    private func getOrBuildLUTTexture(lut: LUT3D) throws -> MTLTexture {
        if let cached = cachedLUTTexture,
           cachedLUTTitle == lut.title,
           cachedLUTSize == lut.size {
            return cached
        }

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

        cachedLUTTexture = tex
        cachedLUTTitle = lut.title
        cachedLUTSize = lut.size
        return tex
    }

    // MARK: - Real-Time Histogram

    public func computeHistogram(from texture: MTLTexture, bins: Int = 64) -> HistogramData {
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

        // Stride to sample ~25,000 pixels for instant UI responsiveness
        let pixelStride = max(1, totalPixels / 25000)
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

            rBins[min(maxIdx, Int(r * Float(maxIdx)))] += 1
            gBins[min(maxIdx, Int(g * Float(maxIdx)))] += 1
            bBins[min(maxIdx, Int(b * Float(maxIdx)))] += 1
            lBins[min(maxIdx, Int(l * Float(maxIdx)))] += 1

            if l <= 0.005 { shadowClipCount += 1 }
            if l >= 0.995 { hiClipCount += 1 }
            sampled += 1
        }

        let peak = max(1, max(rBins.max() ?? 1, gBins.max() ?? 1, bBins.max() ?? 1, lBins.max() ?? 1))
        let denom = Float(peak)
        return HistogramData(
            red: rBins.map { Float($0) / denom },
            green: gBins.map { Float($0) / denom },
            blue: bBins.map { Float($0) / denom },
            luma: lBins.map { Float($0) / denom },
            shadowClipped: Float(shadowClipCount) / Float(max(1, sampled)) > 0.015,
            highlightClipped: Float(hiClipCount) / Float(max(1, sampled)) > 0.015
        )
    }
}
