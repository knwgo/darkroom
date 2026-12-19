import SwiftUI
import MetalKit
import AppKit
import QuartzCore
import DarkroomCore

/// Real-time 60fps Metal view simulating physical darkroom chemical development in optical-density space.
/// Supports 5 distinct physical film processes:
/// - B&W Silver Gelatin (blank fiber paper -> deepest blacks emerge first via H&D induction -> red safelight -> 5000K viewing lamp)
/// - C-41 / RA-4 Color Negative (staggered C/M/Y dye couplers + metallic silver veil -> Bleach-Fix clearing -> 5000K lamp)
/// - ECN-2 Cinema Negative (alkaline pre-bath dissolving matte carbon Remjet backing -> CD-3 cinema color dev -> Bleach-Fix -> 5000K lamp)
/// - E-6 Slide Reversal (true inverted B&W negative first developer -> Reversal Flash -> positive dye emergence -> 5000K light table)
/// - Instant Diffusion (roller-spread teal-grey opacifier paste -> staggered cyan-first dye diffusion -> haze clearing)
struct DevelopingTrayMetalView: NSViewRepresentable {
    let image: NSImage
    let process: FilmProcess
    let elapsed: Double
    let duration: Double
    let seed: UInt32
    let isCompleted: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.framebufferOnly = true
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        view.clearColor = MTLClearColor(red: 0.032, green: 0.030, blue: 0.029, alpha: 1.0)
        if let metalLayer = view.layer as? CAMetalLayer {
            metalLayer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        }
        view.delegate = context.coordinator
        context.coordinator.setup(device: view.device)
        context.coordinator.updateImage(image)
        context.coordinator.updateState(
            process: process,
            elapsed: elapsed,
            duration: duration,
            seed: seed,
            isCompleted: isCompleted
        )
        return view
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        context.coordinator.updateImage(image)
        context.coordinator.updateState(
            process: process,
            elapsed: elapsed,
            duration: duration,
            seed: seed,
            isCompleted: isCompleted
        )
        nsView.setNeedsDisplay(nsView.bounds)
    }

    // MARK: - Uniforms (must match MSL layout)

    struct TrayUniforms {
        var elapsed: Float
        var duration: Float
        var processCode: Int32
        var isCompleted: Int32
        var viewSize: SIMD2<Float>
        var imageSize: SIMD2<Float>
        var seed: Float
        var pad0: Float = 0
        var pad1: Float = 0
        var pad2: Float = 0
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MTKViewDelegate {
        private var device: MTLDevice?
        private var commandQueue: MTLCommandQueue?
        private var pipelineState: MTLRenderPipelineState?
        private var sourceTexture: MTLTexture?
        private weak var uploadedImage: NSImage?
        private var imagePixelSize: SIMD2<Float> = SIMD2<Float>(1, 1)

        private var process: FilmProcess = .colorNegative
        private var elapsed: Double = 0
        private var duration: Double = 40.0
        private var seed: UInt32 = 1
        private var isCompleted: Bool = false

        func setup(device: MTLDevice?) {
            guard let device = device else { return }
            self.device = device
            self.commandQueue = device.makeCommandQueue()

            do {
                let library = try device.makeLibrary(source: Self.metalSource, options: nil)
                guard let vfn = library.makeFunction(name: "tray_vertex"),
                      let ffn = library.makeFunction(name: "tray_fragment") else {
                    return
                }
                let desc = MTLRenderPipelineDescriptor()
                desc.vertexFunction = vfn
                desc.fragmentFunction = ffn
                desc.colorAttachments[0].pixelFormat = .bgra8Unorm
                self.pipelineState = try device.makeRenderPipelineState(descriptor: desc)
            } catch {
                // Silent fallback; view stays dark tray background if shader fails
            }
        }

        func updateImage(_ nsImage: NSImage) {
            guard uploadedImage !== nsImage, let device = device else { return }
            var rect = CGRect(origin: .zero, size: nsImage.size)
            guard let cgImage = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { return }

            let loader = MTKTextureLoader(device: device)
            let options: [MTKTextureLoader.Option: Any] = [
                .SRGB: false,
                .generateMipmaps: true,
                .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
                .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
            ]
            if let tex = try? loader.newTexture(cgImage: cgImage, options: options) {
                self.sourceTexture = tex
                self.imagePixelSize = SIMD2<Float>(Float(tex.width), Float(tex.height))
                self.uploadedImage = nsImage
            }
        }

        func updateState(process: FilmProcess, elapsed: Double, duration: Double, seed: UInt32, isCompleted: Bool) {
            self.process = process
            self.elapsed = elapsed
            self.duration = max(1.0, duration)
            self.seed = seed
            self.isCompleted = isCompleted
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let pipeline = pipelineState,
                  let queue = commandQueue,
                  let texture = sourceTexture,
                  let passDesc = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let cmdBuf = queue.makeCommandBuffer(),
                  let encoder = cmdBuf.makeRenderCommandEncoder(descriptor: passDesc) else {
                return
            }

            let processCode: Int32
            switch process {
            case .colorNegative: processCode = 1
            case .bwNegative: processCode = 2
            case .slide: processCode = 3
            case .instant: processCode = 4
            case .cinemaNegative: processCode = 5
            }

            var uniforms = TrayUniforms(
                elapsed: Float(elapsed),
                duration: Float(duration),
                processCode: processCode,
                isCompleted: isCompleted ? 1 : 0,
                viewSize: SIMD2<Float>(Float(max(1, view.drawableSize.width)), Float(max(1, view.drawableSize.height))),
                imageSize: imagePixelSize,
                seed: Float(seed % 10000) * 0.137
            )

            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<TrayUniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()

            cmdBuf.present(drawable)
            cmdBuf.commit()
        }

        // MARK: - Runtime-Compiled Metal Shader (Physical Darkroom Chemistry)

        private static let metalSource: String = """
        #include <metal_stdlib>
        using namespace metal;

        struct TrayUniforms {
            float elapsed;
            float duration;
            int processCode;   // 1 = C-41/RA-4, 2 = B&W Silver, 3 = E-6 Slide, 4 = Instant, 5 = ECN-2 Cinema
            int isCompleted;
            float2 viewSize;
            float2 imageSize;
            float seed;
            float pad0;
            float pad1;
            float pad2;
        };

        struct VertexOut {
            float4 position [[position]];
            float2 uv;
        };

        vertex VertexOut tray_vertex(uint vid [[vertex_id]]) {
            float2 pos[3] = {
                float2(-1.0, -1.0),
                float2( 3.0, -1.0),
                float2(-1.0,  3.0)
            };
            float2 uv[3] = {
                float2(0.0, 1.0),
                float2(2.0, 1.0),
                float2(0.0, -1.0)
            };
            VertexOut out;
            out.position = float4(pos[vid], 0.0, 1.0);
            out.uv = uv[vid];
            return out;
        }

        static inline float safeSmooth(float e0, float e1, float x) {
            float t = clamp((x - e0) / max(1e-5, e1 - e0), 0.0, 1.0);
            return t * t * (3.0 - 2.0 * t);
        }

        static inline float hash21(float2 p) {
            p = fract(p * float2(123.34, 456.21));
            p += dot(p, p + 45.32);
            return fract(p.x * p.y);
        }

        static inline float vnoise(float2 p) {
            float2 i = floor(p);
            float2 f = fract(p);
            float2 u = f * f * (3.0 - 2.0 * f);
            float a = hash21(i);
            float b = hash21(i + float2(1.0, 0.0));
            float c = hash21(i + float2(0.0, 1.0));
            float d = hash21(i + float2(1.0, 1.0));
            return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
        }

        static inline float fbm3(float2 p) {
            float v = 0.0;
            float a = 0.5;
            float2x2 rot = float2x2(0.80, -0.60, 0.60, 0.80);
            for (int i = 0; i < 3; i++) {
                v += a * vnoise(p);
                p = rot * p * 2.05 + float2(17.1, 31.7);
                a *= 0.5;
            }
            return v;
        }

        static inline float3 srgbToLinear(float3 c) {
            float3 lo = c / 12.92;
            float3 hi = pow(max(c + 0.055, 0.0) / 1.055, 2.4);
            return select(hi, lo, c <= 0.04045);
        }

        static inline float3 linearToSrgb(float3 c) {
            c = clamp(c, 0.0, 1.0);
            float3 lo = c * 12.92;
            float3 hi = 1.055 * pow(c, 1.0 / 2.4) - 0.055;
            return select(hi, lo, c <= 0.0031308);
        }

        static inline float3 sampleBlurredLinear(
            texture2d<float> tex,
            sampler s,
            float2 uv,
            float blurPx,
            float2 invImgSize
        ) {
            float3 center = srgbToLinear(tex.sample(s, uv).rgb);
            if (blurPx < 0.15) return center;
            float2 stepUV = invImgSize * blurPx;
            float3 acc = center * 0.24;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2( stepUV.x, 0.0), 0.0, 1.0)).rgb) * 0.12;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2(-stepUV.x, 0.0), 0.0, 1.0)).rgb) * 0.12;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2(0.0,  stepUV.y), 0.0, 1.0)).rgb) * 0.12;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2(0.0, -stepUV.y), 0.0, 1.0)).rgb) * 0.12;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2( stepUV.x,  stepUV.y) * 0.72, 0.0, 1.0)).rgb) * 0.07;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2(-stepUV.x,  stepUV.y) * 0.72, 0.0, 1.0)).rgb) * 0.07;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2( stepUV.x, -stepUV.y) * 0.72, 0.0, 1.0)).rgb) * 0.07;
            acc += srgbToLinear(tex.sample(s, clamp(uv + float2(-stepUV.x, -stepUV.y) * 0.72, 0.0, 1.0)).rgb) * 0.07;
            return acc;
        }

        fragment float4 tray_fragment(
            VertexOut in [[stage_in]],
            texture2d<float> photoTex [[texture(0)]],
            constant TrayUniforms& u [[buffer(0)]]
        ) {
            constexpr sampler linSamp(address::clamp_to_edge, filter::linear, mip_filter::linear);

            float t = u.isCompleted != 0 ? u.duration : clamp(u.elapsed, 0.0, u.duration);
            float2 viewPx = in.uv * u.viewSize;
            float minDim = min(u.viewSize.x, u.viewSize.y);
            float imgAspect = u.imageSize.x / max(1.0, u.imageSize.y);

            // Physical darkroom lighting progress per process
            float lampOn = 0.0;
            if (u.processCode == 2) {
                lampOn = (u.isCompleted != 0) ? 1.0 : safeSmooth(30.0, 32.8, t);
            } else if (u.processCode == 1) {
                lampOn = (u.isCompleted != 0) ? 1.0 : safeSmooth(34.0, 36.8, t);
            } else if (u.processCode == 5) {
                lampOn = (u.isCompleted != 0) ? 1.0 : safeSmooth(37.0, 39.8, t);
            } else if (u.processCode == 3) {
                lampOn = (u.isCompleted != 0) ? 1.0 : safeSmooth(34.0, 36.8, t);
            } else {
                lampOn = (u.isCompleted != 0) ? 1.0 : safeSmooth(30.0, 35.0, t);
            }

            // Carrier & frame geometry per process (purely darkroom presentation — exported JPEG is untouched)
            // Frameless full-bleed prints for B&W, C-41 and E-6; classic instant card frame only for Instant film
            float outerPad = minDim * (u.processCode == 4 ? 0.052 : 0.062);
            float borderSide = (u.processCode == 4) ? (minDim * 0.026) : 0.0;
            float borderTop = borderSide;
            float borderBottom = (u.processCode == 4) ? (minDim * 0.092) : 0.0;

            float2 availPhoto = max(
                u.viewSize - float2((outerPad + borderSide) * 2.0, outerPad * 2.0 + borderTop + borderBottom),
                float2(1.0)
            );
            float availAspect = availPhoto.x / max(1.0, availPhoto.y);
            float2 photoBox = (imgAspect > availAspect)
                ? float2(availPhoto.x, availPhoto.x / imgAspect)
                : float2(availPhoto.y * imgAspect, availPhoto.y);

            // Shift photo slightly up for Instant film's iconic wider bottom reagent pod chin
            float chinShiftY = (borderBottom - borderTop) * 0.5;
            float2 photoCenter = u.viewSize * 0.5 - float2(0.0, chinShiftY);
            float2 relPhoto = viewPx - photoCenter;
            float2 halfPhoto = photoBox * 0.5;
            float2 photoUV = clamp((relPhoto + halfPhoto) / photoBox, 0.0, 1.0);

            // Signed distance to exposed image window (1.5px smooth AA)
            float2 pDelta = abs(relPhoto) - halfPhoto;
            float pOut = length(max(pDelta, 0.0));
            float pSigned = pOut + min(max(pDelta.x, pDelta.y), 0.0);
            float photoMask = 1.0 - safeSmooth(-0.75, 0.75, pSigned);

            // Outer physical carrier rectangle (fiber paper sheet / frameless slide / instant card)
            float2 carrierSize = float2(photoBox.x + borderSide * 2.0, photoBox.y + borderTop + borderBottom);
            float2 carrierCenter = u.viewSize * 0.5;
            float2 relCarrier = viewPx - carrierCenter;
            float2 halfCarrier = carrierSize * 0.5;
            float carrierRadius = (u.processCode == 4) ? 3.5 : 1.0;
            float2 cDelta = abs(relCarrier) - (halfCarrier - carrierRadius);
            float cSigned = length(max(cDelta, 0.0)) + min(max(cDelta.x, cDelta.y), 0.0) - carrierRadius;
            float carrierMask = 1.0 - safeSmooth(-0.85, 0.85, cSigned);
            float carrierOut = max(0.0, cSigned);

            // Refined soft contact + ambient shadow
            float contactShadow = exp(-carrierOut * carrierOut / (2.0 * 4.0 * 4.0)) * 0.44;
            float ambientShadow = exp(-carrierOut * carrierOut / (2.0 * 22.0 * 22.0)) * 0.36;
            float shadow = clamp(contactShadow + ambientShadow * 0.72, 0.0, 0.72);

            // =================================================================
            // REFINED ANODIZED OBSIDIAN DARKROOM TRAY / 5000K LIGHT TABLE
            // True rounded-box inner distance eliminates 45-degree corner creases
            // =================================================================
            float2 normCenter = (in.uv - 0.5) * float2(u.viewSize.x / max(1.0, u.viewSize.y), 1.0);
            float radial = exp(-dot(normCenter, normCenter) * 2.1);
            float2 lampDelta = (in.uv - float2(0.5, -0.08)) * float2(1.0, 0.78);
            float overheadBeam = 0.65 + 0.35 * exp(-dot(lampDelta, lampDelta) * 1.40);
            float fineTrayGrain = (vnoise(viewPx * 0.40 + u.seed) - 0.5) * 0.005;

            // Smooth rounded-rectangle inward distance from the tray's outer border
            float trayCornerR = minDim * 0.055;
            float2 trayHalf = u.viewSize * 0.5;
            float2 tDelta = abs(viewPx - trayHalf) - (trayHalf - trayCornerR);
            float traySigned = length(max(tDelta, 0.0)) + min(max(tDelta.x, tDelta.y), 0.0) - trayCornerR;
            float wallDist = max(0.0, -traySigned);

            float rimWidth = minDim * 0.014;
            float slopeWidth = minDim * 0.046;
            // Crisp, subtle machined anodized rim specular + smooth recessed bevel
            float rimHighlight = exp(-pow((wallDist - rimWidth * 0.7) / max(1.5, rimWidth * 0.38), 2.0));
            float innerWallShade = 1.0 - 0.32 * (1.0 - safeSmooth(rimWidth, rimWidth + slopeWidth, wallDist));

            // Whisper-subtle molded ribs along the obsidian basin floor
            float ribMask = safeSmooth(rimWidth + slopeWidth * 0.7, rimWidth + slopeWidth * 1.5, wallDist);
            float ribPattern = 0.5 + 0.5 * cos(in.uv.x * 3.14159265 * 16.0);
            float trayRibs = pow(ribPattern, 8.0) * ribMask * 0.009;

            // Clean graphite-obsidian enamel base (no muddy brown cast)
            float3 obsidianBase = float3(0.016, 0.016, 0.018);
            float3 lit5000KSurface = float3(0.54, 0.52, 0.48) * overheadBeam;

            float3 trayBg = float3(0.0);
            if (u.processCode == 2) {
                // B&W: Deep obsidian tray kissed softly by low ruby safelight -> clean 5000K viewing surface
                float3 darkBasin = obsidianBase + float3(0.065, 0.007, 0.004) * radial;
                darkBasin = darkBasin * innerWallShade
                          + float3(0.048, 0.012, 0.010) * rimHighlight * (1.0 - in.uv.y * 0.40)
                          + float3(0.025, 0.005, 0.004) * trayRibs;

                float3 litBasin = lit5000KSurface * mix(0.88, 1.0, innerWallShade)
                                + float3(0.08, 0.078, 0.074) * rimHighlight * (1.0 - in.uv.y * 0.35)
                                + float3(0.03, 0.029, 0.027) * trayRibs;
                trayBg = mix(darkBasin, litBasin, lampOn) + fineTrayGrain;
            } else if (u.processCode == 1) {
                // C-41 / RA-4: Deep graphite-obsidian tray under subtle warm-amber glow -> clean 5000K surface
                float3 darkBasin = obsidianBase + float3(0.055, 0.018, 0.006) * radial;
                darkBasin = darkBasin * innerWallShade
                          + float3(0.045, 0.022, 0.012) * rimHighlight * (1.0 - in.uv.y * 0.40)
                          + float3(0.024, 0.010, 0.005) * trayRibs;

                float3 litBasin = lit5000KSurface * mix(0.88, 1.0, innerWallShade)
                                + float3(0.08, 0.078, 0.074) * rimHighlight * (1.0 - in.uv.y * 0.35)
                                + float3(0.03, 0.029, 0.027) * trayRibs;
                trayBg = mix(darkBasin, litBasin, lampOn) + fineTrayGrain;
            } else if (u.processCode == 5) {
                // ECN-2 Cinema Lab: Cool graphite-teal alkaline pre-bath -> warm amber CD-3 cinema tank -> 5000K inspection surface
                float cd3Shift = (u.isCompleted != 0) ? 1.0 : safeSmooth(9.5, 13.5, t);
                float3 preBathGlow = float3(0.018, 0.032, 0.040) * radial;
                float3 devGlow = float3(0.056, 0.022, 0.008) * radial;
                float3 darkBasin = obsidianBase + mix(preBathGlow, devGlow, cd3Shift);
                float3 rimTint = mix(float3(0.028, 0.040, 0.046), float3(0.048, 0.025, 0.013), cd3Shift);
                darkBasin = darkBasin * innerWallShade
                          + rimTint * rimHighlight * (1.0 - in.uv.y * 0.40)
                          + mix(float3(0.012, 0.018, 0.022), float3(0.024, 0.011, 0.006), cd3Shift) * trayRibs;

                float3 litBasin = lit5000KSurface * mix(0.88, 1.0, innerWallShade)
                                + float3(0.08, 0.078, 0.074) * rimHighlight * (1.0 - in.uv.y * 0.35)
                                + float3(0.03, 0.029, 0.027) * trayRibs;
                trayBg = mix(darkBasin, litBasin, lampOn) + fineTrayGrain;
            } else if (u.processCode == 3) {
                // E-6: Sleek obsidian glass table -> luminous 5000K frosted light table
                float3 darkTable = (obsidianBase + float3(0.038, 0.016, 0.008) * radial) * innerWallShade
                                 + float3(0.032, 0.028, 0.025) * rimHighlight * (1.0 - in.uv.y * 0.45);
                float3 litTable = float3(0.66, 0.635, 0.585) * (0.76 + 0.24 * radial);
                litTable *= mix(0.90, 1.0, safeSmooth(0.0, slopeWidth * 0.85, wallDist));
                trayBg = mix(darkTable, litTable, lampOn) + fineTrayGrain * 0.5;
            } else {
                // Instant: Refined dark anodized slate desk
                float3 benchDark = obsidianBase + float3(0.020, 0.019, 0.019) * overheadBeam;
                float3 benchLit = float3(0.058, 0.055, 0.052) * overheadBeam;
                trayBg = mix(benchDark, benchLit, lampOn) * mix(0.86, 1.0, innerWallShade)
                       + float3(0.035, 0.033, 0.031) * rimHighlight * (1.0 - in.uv.y * 0.4)
                       + fineTrayGrain;
            }

            float3 outBgLinear = trayBg * (1.0 - shadow);
            if (carrierMask <= 0.0005) {
                return float4(linearToSrgb(outBgLinear), 1.0);
            }

            // =================================================================
            // PHYSICAL CARRIER BORDER (Seamless Fiber Paper for B&W/C-41, Instant Card for Polaroid)
            // =================================================================
            float paperFiber = (vnoise(viewPx * 0.55 + u.seed * 1.3) - 0.5) * 0.012
                             + (vnoise(viewPx * 0.14 + u.seed * 0.7) - 0.5) * 0.006;
            float bevelHighlight = exp(-pow((cSigned + 1.2) / 1.4, 2.0)) * (relCarrier.y < 0.0 ? 0.04 : -0.02);

            float3 carrierLinear = float3(0.0);
            if (u.processCode == 2) {
                // B&W: Exact same paper & subdued ruby safelight math as unexposed image area -> ZERO premature inner box!
                float3 purePaper = float3(0.92, 0.895, 0.855) + paperFiber;
                float paperRefl = dot(purePaper, float3(0.25, 0.65, 0.10));
                float3 safePaper = float3(paperRefl * 0.52, paperRefl * 0.052, paperRefl * 0.022);
                carrierLinear = mix(safePaper, purePaper + bevelHighlight, lampOn);
            } else if (u.processCode == 1 || u.processCode == 5) {
                // C-41 / ECN-2 frameless print sheet
                float3 purePaper = float3(0.91, 0.87, 0.81) + paperFiber;
                float3 amberPaper = float3(
                    purePaper.r * 0.72 + purePaper.g * 0.14,
                    purePaper.g * 0.36 + purePaper.r * 0.08,
                    purePaper.b * 0.12
                );
                float bleachPeek = (u.isCompleted != 0)
                    ? 0.0
                    : ((u.processCode == 5) ? safeSmooth(25.0, 36.5, t) * 0.28 : safeSmooth(22.0, 33.5, t) * 0.28);
                float3 bathPaper = mix(amberPaper, purePaper * float3(0.94, 0.86, 0.74), bleachPeek);
                if (u.processCode == 5 && u.isCompleted == 0) {
                    // Match matte carbon Remjet edge during pre-bath so zero amber hairline peeks around black carbon
                    float remjetRim = 1.0 - safeSmooth(5.5, 10.8, t);
                    bathPaper = mix(bathPaper, float3(0.016, 0.019, 0.023), remjetRim);
                }
                float3 finalPaper = float3(0.935, 0.915, 0.885) + paperFiber + bevelHighlight;
                carrierLinear = mix(bathPaper, finalPaper, lampOn);
            } else if (u.processCode == 3) {
                // E-6 frameless transparency
                carrierLinear = outBgLinear;
            } else {
                // Instant classic ivory card frame with recessed window crease & bottom reagent pod chin
                float windowCrease = exp(-pow((pSigned - 0.8) / 1.8, 2.0)) * 0.09;
                float3 instantCard = float3(0.915, 0.90, 0.872) + paperFiber * 1.1 + bevelHighlight;
                float chinGrad = safeSmooth(halfPhoto.y, halfCarrier.y, relPhoto.y);
                instantCard *= (1.0 - 0.035 * chinGrad) * (1.0 - windowCrease);
                carrierLinear = instantCard * (0.91 + 0.09 * overheadBeam);
            }

            // If pixel is on the carrier border outside the exposed image window
            if (photoMask <= 0.0005) {
                return float4(linearToSrgb(mix(outBgLinear, carrierLinear, carrierMask)), 1.0);
            }

            // Completed fast path: pure unaltered print inside physical carrier
            if (u.isCompleted != 0) {
                float3 finalLin = srgbToLinear(photoTex.sample(linSamp, photoUV).rgb);
                float3 inCarrier = mix(carrierLinear, finalLin, photoMask);
                return float4(linearToSrgb(mix(outBgLinear, inCarrier, carrierMask)), 1.0);
            }

            // Organic chemical convection / agitation field unique to this print's seed
            float2 flowUV = photoUV * float2(imgAspect, 1.0) * 2.4 + float2(u.seed, u.seed * 0.61);
            float chemFlow = fbm3(flowUV + float2(t * 0.028, -t * 0.019));
            float finePaper = (vnoise(photoUV * 260.0 + u.seed) - 0.5) * 0.014;
            float2 invImg = 1.0 / max(u.imageSize, float2(1.0));

            float3 resultLinear = float3(0.0);

            if (u.processCode == 2) {
                // =================================================================
                // 1. B&W SILVER GELATIN (38.0s)
                // Slow, continuous H&D induction + optical density growth across 5s -> 28s
                // =================================================================
                float blurPx = 12.0 * (1.0 - safeSmooth(5.0, 27.0, t));
                float3 targetLin = sampleBlurredLinear(photoTex, linSamp, photoUV, blurPx, invImg);
                float targetLuma = clamp(dot(targetLin, float3(0.2126, 0.7152, 0.0722)), 0.003, 1.0);

                // Target silver optical density D = -log10(Y)
                float dTarget = -log10(targetLuma);

                // Deepest blacks break induction ~5-7s; midtones ~10-16s; light highlights ~17-24s
                float tInd = 4.6 + 9.2 * exp(-dTarget * 1.10) + (chemFlow - 0.5) * 4.2;
                float dt = max(0.0, t - tInd);
                // Slower chemical rate (0.074) so silver keeps building visibly all the way to 28s
                float chemGrowth = 1.0 - exp(-0.074 * dt);
                float fixLock = safeSmooth(24.0, 30.5, t);
                float dCur = dTarget * mix(chemGrowth, 1.0, fixLock);

                float3 fiberPaper = float3(0.92, 0.895, 0.855) + paperFiber;
                float silverTrans = pow(10.0, -dCur);
                float3 developedBW = fiberPaper * silverTrans;
                float exactBlend = safeSmooth(29.5, 34.0, t);
                float3 truePrint = mix(developedBW, targetLin, exactBlend);

                // Monochromatic 640nm deep ruby Red Safelight -> synchronized 5000K Viewing Lamp at 30.0s
                // Matches carrierLinear exactly while unexposed so blank fiber paper is 100% seamless
                float paperReflect = dot(truePrint, float3(0.25, 0.65, 0.10));
                float3 safelightView = float3(paperReflect * 0.52, paperReflect * 0.052, paperReflect * 0.022);

                float wave = 0.0;
                for (int w = 0; w < 3; w++) {
                    float wt0 = 3.0 + float(w) * 9.0;
                    float wp = safeSmooth(wt0, wt0 + 6.0, t);
                    float env = sin(wp * 3.14159265);
                    float diag = (photoUV.x * 0.82 + photoUV.y * 0.45) - (wp * 1.55 - 0.25);
                    wave += exp(-diag * diag * 26.0) * env * 0.055;
                }
                safelightView += float3(0.95, 0.24, 0.10) * wave * (1.0 - lampOn);

                resultLinear = mix(safelightView, truePrint, lampOn);

            } else if (u.processCode == 1) {
                // =================================================================
                // 2. C-41 / RA-4 COLOR NEGATIVE (42.0s)
                // Continuous slow emergence (5s -> 24s) + visible Bleach-Fix clearing (22s -> 34s)
                // =================================================================
                float blurPx = 12.5 * (1.0 - safeSmooth(5.0, 30.0, t));
                float3 targetLin = sampleBlurredLinear(photoTex, linSamp, photoUV, blurPx, invImg);
                float3 clampedRGB = clamp(targetLin, 0.003, 1.0);
                float3 dCMY = -log10(clampedRGB);
                float dMean = dot(dCMY, float3(0.30, 0.55, 0.15));

                // Subtle, natural multi-layer stagger (0.55s) anchored on neutral silver density
                // so early emergence looks warm & organic without greenish color fringing
                float flowOffset = (chemFlow - 0.5) * 4.4;
                float baseInd = 4.8 + 9.6 * exp(-dMean * 1.08) + flowOffset;
                float3 dt = max(float3(0.0), float3(t - baseInd, t - (baseInd + 0.55), t - (baseInd + 1.10)));
                // Slow continuous growth rate (0.068) so shadows, midtones & snow highlights emerge steadily
                float3 dyeGrowth = 1.0 - exp(-0.068 * dt);
                float fixLock = safeSmooth(25.0, 34.0, t);
                float3 dCur = dCMY * mix(dyeGrowth, float3(1.0), fixLock);

                // Unbleached metallic silver veil builds during color dev, then visibly clears during Bleach-Fix (21.5-34s)
                float silverBuild = safeSmooth(5.0, 21.0, t);
                float bleachFront = safeSmooth(21.5 + (chemFlow - 0.5) * 4.2, 33.8 + (chemFlow - 0.5) * 4.2, t);
                float residualSilver = silverBuild * (1.0 - bleachFront);

                float3 paperBase = float3(0.91, 0.87, 0.81) + finePaper;
                float3 dyeTrans = pow(float3(10.0), -dCur);
                float3 colorDev = paperBase * dyeTrans;

                // Before bleach-fix: metallic silver mutes chroma and adds dense warm-sepia silver veil;
                // during bleach-fix: veil dissolves visibly and true dye chroma blooms through!
                float devLuma = dot(colorDev, float3(0.2126, 0.7152, 0.0722));
                float3 silverVeiled = mix(colorDev, float3(devLuma * 0.74, devLuma * 0.67, devLuma * 0.57), residualSilver * 0.68);
                // Subtle density lift as opaque silver washes out
                silverVeiled *= mix(0.84, 1.0, 1.0 - residualSilver * 0.55);

                float exactBlend = safeSmooth(33.5, 37.5, t);
                float3 truePrint = mix(silverVeiled, targetLin, exactBlend);

                // Deep amber darkroom light slightly opens up during Bleach-Fix so clearing colors are visibly felt,
                // then transitions cleanly into synchronized 5000K viewing lamp at 34.0s
                float bleachPeek = safeSmooth(22.0, 33.5, t) * 0.28;
                float3 amberLit = float3(
                    truePrint.r * 0.72 + truePrint.g * 0.14,
                    truePrint.g * 0.36 + truePrint.r * 0.08,
                    truePrint.b * 0.12
                );
                float3 bathView = mix(amberLit, truePrint * float3(0.94, 0.86, 0.74), bleachPeek);

                float wave = 0.0;
                for (int w = 0; w < 3; w++) {
                    float wt0 = 3.0 + float(w) * 10.0;
                    float wp = safeSmooth(wt0, wt0 + 6.4, t);
                    float env = sin(wp * 3.14159265);
                    float diag = (photoUV.x * 0.80 + photoUV.y * 0.48) - (wp * 1.55 - 0.25);
                    wave += exp(-diag * diag * 24.0) * env * 0.055;
                }
                bathView += float3(0.95, 0.48, 0.16) * wave * (1.0 - lampOn);

                resultLinear = mix(bathView, truePrint, lampOn);

            } else if (u.processCode == 5) {
                // =================================================================
                // 2b. ECN-2 CINEMA NEGATIVE (45.0s)
                // Phase 1 (0..11s): Alkaline Pre-Bath dissolves matte carbon Remjet backing in swirling ink plumes
                // Phase 2 (11..24.5s): CD-3 Cinema Color Developer staggered optical-density emergence
                // Phase 3 (24.5..37s): Bleach-Fix clears metallic silver veil so cinema tones bloom
                // Phase 4 (37..45s): 5000K Cinema Inspection Lamp turns on
                // =================================================================
                float blurPx = 12.5 * (1.0 - safeSmooth(11.0, 33.0, t));
                float3 targetLin = sampleBlurredLinear(photoTex, linSamp, photoUV, blurPx, invImg);
                float3 clampedRGB = clamp(targetLin, 0.003, 1.0);
                float3 dCMY = -log10(clampedRGB);
                float dMean = dot(dCMY, float3(0.30, 0.55, 0.15));

                // CD-3 color development begins after alkaline pre-bath clears Remjet (~11s)
                float flowOffset = (chemFlow - 0.5) * 4.2;
                float baseInd = 11.2 + 8.6 * exp(-dMean * 1.08) + flowOffset;
                // Subtle cyan-first stagger characteristic of cinema emulsion layers
                float3 dt = max(float3(0.0), float3(t - baseInd, t - (baseInd + 0.50), t - (baseInd + 1.05)));
                float3 dyeGrowth = 1.0 - exp(-0.072 * dt);
                float fixLock = safeSmooth(28.0, 36.8, t);
                float3 dCur = dCMY * mix(dyeGrowth, float3(1.0), fixLock);

                // Unbleached metallic silver veil builds during CD-3 dev, then clears visibly during Bleach-Fix (24.5..36.8s)
                float silverBuild = safeSmooth(11.5, 24.0, t);
                float bleachFront = safeSmooth(24.5 + (chemFlow - 0.5) * 4.0, 36.6 + (chemFlow - 0.5) * 4.0, t);
                float residualSilver = silverBuild * (1.0 - bleachFront);

                float3 paperBase = float3(0.90, 0.86, 0.80) + finePaper;
                float3 dyeTrans = pow(float3(10.0), -dCur);
                float3 colorDev = paperBase * dyeTrans;

                float devLuma = dot(colorDev, float3(0.2126, 0.7152, 0.0722));
                // Cinema CD-3 metallic veil carries a faint slate-silver depth before bleach-fix clears
                float3 silverVeiled = mix(colorDev, float3(devLuma * 0.68, devLuma * 0.66, devLuma * 0.62), residualSilver * 0.70);
                silverVeiled *= mix(0.83, 1.0, 1.0 - residualSilver * 0.55);

                float exactBlend = safeSmooth(36.2, 40.2, t);
                float3 truePrint = mix(silverVeiled, targetLin, exactBlend);

                // Amber darkroom bath view opening subtly during Bleach-Fix
                float bleachPeek = safeSmooth(25.0, 36.5, t) * 0.28;
                float3 amberLit = float3(
                    truePrint.r * 0.70 + truePrint.g * 0.14,
                    truePrint.g * 0.36 + truePrint.r * 0.08,
                    truePrint.b * 0.13
                );
                float3 cd3View = mix(amberLit, truePrint * float3(0.94, 0.87, 0.76), bleachPeek);

                // Phase 1: Matte Carbon-Black Remjet Backing Dissolution (0..11.2s)
                // Domain-warped alkaline bath plumes peel carbon soot diagonally off the cinema strip
                float2 warpUV = photoUV * float2(imgAspect, 1.0) * 3.1 + float2(u.seed * 1.13, u.seed * 0.47);
                float2 swirl = float2(
                    fbm3(warpUV + float2(t * 0.065, -t * 0.035)),
                    fbm3(warpUV + float2(-t * 0.042, t * 0.058) + float2(5.2, 1.9))
                );
                float carbonField = fbm3(warpUV * 1.35 + (swirl - 0.5) * 1.65);
                float sootMicro = (vnoise(photoUV * 340.0 + u.seed * 2.1) - 0.5) * 0.008;
                // Gentle diagonal wash sweep across the frame + swirling fluid breakup
                float diagBias = (photoUV.x * 0.52 + (1.0 - photoUV.y) * 0.32) * 0.24;
                float washProgress = safeSmooth(1.4, 10.8, t);
                float dissolveThreshold = mix(-0.18, 1.22, washProgress);
                float remjetDensity = safeSmooth(dissolveThreshold - 0.24, dissolveThreshold + 0.18, carbonField * 0.78 + diagBias);
                // Keep 100% solid carbon sheet right at immersion (t < 1.2s), fully washed clean by t = 11.4s
                remjetDensity = mix(1.0, remjetDensity, safeSmooth(0.8, 2.2, t)) * (1.0 - safeSmooth(10.6, 11.6, t));

                // Wispy suspended black-ink slurry halo right along the dissolving frontier
                float inkMist = sin(remjetDensity * 3.14159265) * (1.0 - safeSmooth(10.2, 11.8, t)) * 0.52;
                float3 carbonMatte = float3(0.014, 0.016, 0.019) + sootMicro;
                // Subtle cool-alkaline surface sheen on wet carbon backing
                carbonMatte += float3(0.010, 0.017, 0.022) * (0.4 + 0.6 * swirl.x);

                // Alkaline bath liquid wave reflections during pre-bath + CD-3 agitation waves later
                float preWave = 0.0;
                for (int w = 0; w < 2; w++) {
                    float wt0 = 1.6 + float(w) * 4.4;
                    float wp = safeSmooth(wt0, wt0 + 4.8, t);
                    float env = sin(wp * 3.14159265);
                    float diag = (photoUV.x * 0.78 + photoUV.y * 0.44) - (wp * 1.50 - 0.25);
                    preWave += exp(-diag * diag * 22.0) * env * 0.045;
                }
                float devWave = 0.0;
                for (int w = 0; w < 3; w++) {
                    float wt0 = 11.5 + float(w) * 8.2;
                    float wp = safeSmooth(wt0, wt0 + 6.0, t);
                    float env = sin(wp * 3.14159265);
                    float diag = (photoUV.x * 0.80 + photoUV.y * 0.48) - (wp * 1.55 - 0.25);
                    devWave += exp(-diag * diag * 24.0) * env * 0.052;
                }

                float3 bathView = mix(cd3View, carbonMatte, clamp(remjetDensity, 0.0, 1.0));
                bathView = mix(bathView, float3(0.028, 0.032, 0.034), inkMist);
                bathView += float3(0.32, 0.54, 0.62) * preWave * (1.0 - safeSmooth(10.0, 12.0, t));
                bathView += float3(0.95, 0.48, 0.16) * devWave * (1.0 - lampOn);

                resultLinear = mix(bathView, truePrint, lampOn);

            } else if (u.processCode == 3) {
                // =================================================================
                // 3. E-6 SLIDE REVERSAL (44.0s)
                // B&W Inverted Negative First Dev -> Reversal Flash -> Positive Dye -> 5000K Backlight
                // =================================================================
                float blurPx = 10.5 * (1.0 - safeSmooth(12.0, 32.0, t));
                float3 targetLin = sampleBlurredLinear(photoTex, linSamp, photoUV, blurPx, invImg);
                float targetLuma = clamp(dot(targetLin, float3(0.2126, 0.7152, 0.0722)), 0.003, 1.0);

                // Phase 1 (0-11.5s): First Developer produces a B&W NEGATIVE silver image
                // (bright scene areas turn dark, dark shadows remain clear on translucent base)
                float invLuma = clamp(1.0 - pow(targetLuma, 0.65), 0.02, 0.98);
                float firstDevProgress = safeSmooth(1.0 + (chemFlow - 0.5) * 2.4, 11.2, t);
                float negSilver = mix(0.28, invLuma * 0.52, firstDevProgress);
                float3 firstDevView = float3(negSilver * 0.72, negSilver * 0.64, negSilver * 0.58);

                // Phase 2 (11.5-15.5s): Chemical Reversal Exposure warm light sweep
                float revP = safeSmooth(11.4, 15.6, t);
                float revSweep = sin(revP * 3.14159265);
                float sweepBand = exp(-pow((photoUV.x - revP) * 2.6, 2.0));
                float revFlash = revSweep * (0.28 + 0.42 * sweepBand);

                // Phase 3 (15.5-34.0s): Color Developer builds positive C/M/Y dyes while
                // Bleach-Fix dissolves the B&W negative silver image!
                float3 clampedRGB = clamp(targetLin, 0.003, 1.0);
                float3 dCMY = -log10(clampedRGB);
                float flowOff = (chemFlow - 0.5) * 3.6;
                float3 dyeP = float3(
                    safeSmooth(15.5 + flowOff, 30.5 + flowOff, t),
                    safeSmooth(16.8 + flowOff, 31.8 + flowOff, t),
                    safeSmooth(18.0 + flowOff, 33.0 + flowOff, t)
                );
                float3 positiveColor = pow(float3(10.0), -dCMY * dyeP);
                float bleachClear = safeSmooth(16.5, 32.5, t);
                float3 slideInTank = mix(firstDevView, positiveColor, bleachClear);

                // Phase 4 (34.0-40.0s): 5000K Light Table Backlight turns on from behind transparency
                float tableOn = safeSmooth(34.0, 40.0, t);
                float dimBacklight = mix(0.26, 1.0, tableOn);
                float3 darkroomTint = mix(float3(0.85, 0.56, 0.36), float3(1.0), tableOn);

                float exactBlend = safeSmooth(35.0, 40.5, t);
                float3 slideFinal = mix(slideInTank * dimBacklight * darkroomTint, targetLin, exactBlend);
                slideFinal += float3(1.0, 0.86, 0.66) * revFlash;

                resultLinear = slideFinal;

            } else {
                // =================================================================
                // 4. INSTANT DIFFUSION / POLAROID (38.0s)
                // Roller spreads teal-grey opacifier -> cyan-first slow dye diffusion -> haze clears
                // =================================================================
                float spread = safeSmooth(0.0, 3.4, t);
                // Slight roller meniscus curve across width
                float meniscus = spread + sin(photoUV.x * 3.14159265) * 0.035 * sin(spread * 3.14159265);
                float covered = safeSmooth(0.0, 0.04, meniscus - (1.0 - photoUV.y));

                // Heavy milky blur slowly sharpening as dyes migrate into receiving layer
                float blurPx = 22.0 * (1.0 - safeSmooth(4.0, 31.5, t));
                float3 targetLin = sampleBlurredLinear(photoTex, linSamp, photoUV, blurPx, invImg);

                // Real Polaroid dye diffusion order: Cyan/Green arrive earlier, Magenta/Yellow later
                float flowOff = (chemFlow - 0.5) * 4.5;
                float diffG = safeSmooth(5.5 + flowOff, 26.5 + flowOff, t);
                float diffB = safeSmooth(6.0 + flowOff, 27.5 + flowOff, t);
                float diffR = safeSmooth(9.5 + flowOff, 32.5 + flowOff, t);

                float3 diffused = float3(
                    mix(0.32, targetLin.r, diffR),
                    mix(0.38, targetLin.g, diffG),
                    mix(0.37, targetLin.b, diffB)
                );

                // Iconic teal-grey opacifier chemical veil slowly clearing
                float opacifierClear = safeSmooth(6.5 + flowOff * 0.7, 33.5 + flowOff * 0.7, t);
                float opacifierAlpha = (1.0 - opacifierClear) * 0.94 * covered;
                float3 opacifierColor = float3(0.24, 0.30, 0.29) + finePaper * 1.4;

                // Subtle contrast build as emulsion settles
                float3 instantState = mix(diffused, opacifierColor, opacifierAlpha);
                // Before roller reaches upper edge, unexposed pale instant base
                instantState = mix(float3(0.30, 0.34, 0.33), instantState, covered);

                float exactBlend = safeSmooth(32.5, 36.5, t);
                resultLinear = mix(instantState, targetLin, exactBlend);
            }

            float3 inCarrier = mix(carrierLinear, resultLinear, photoMask);
            return float4(linearToSrgb(mix(outBgLinear, inCarrier, carrierMask)), 1.0);
        }
        """
    }
}
