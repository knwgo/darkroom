import Foundation
import simd

/// Physical 35mm camera light-leak emitter primitives.
public enum LightLeakEmitterType: Int32, CaseIterable, Sendable {
    case foamSealBleed = 0   // Degraded door foam seal along an edge with wavy baffle cutoff
    case slitBeam = 1        // Tapered directional beam from a film-gate / shutter / hinge slit
    case cornerBloom = 2     // Asymmetric blazing corner latch / hinge flare
    case hingeCreep = 3      // Vertical/horizontal hinge-seam column tapering along the frame
    case windowOrb = 4       // Rear film-reminder window glowing circular/elliptical orb
    case edgeFlameVeil = 5   // Wide atmospheric light-fog veil washing across a side/corner
}

/// GPU-ready single light-leak emitter (64 bytes, 16-byte aligned).
public struct LightLeakEmitterGPU: Sendable {
    /// x: type (0..5), y: edge (0=L,1=R,2=T,3=B), z: pos (0..1), w: spread
    public var geom0: SIMD4<Float>
    /// x: angle (rad), y: intensity, z: reach/asymmetry, w: subSeed
    public var geom1: SIMD4<Float>
    /// rgb: linear-light spectral transmission weights (R, G, B), w: turbulence amount
    public var spectrum: SIMD4<Float>
    /// x: secondary pos/radius, y: hardness (baffle sharpness), z: hotspot bias, w: reserved
    public var shape: SIMD4<Float>

    public init(
        geom0: SIMD4<Float> = .zero,
        geom1: SIMD4<Float> = .zero,
        spectrum: SIMD4<Float> = .zero,
        shape: SIMD4<Float> = .zero
    ) {
        self.geom0 = geom0
        self.geom1 = geom1
        self.spectrum = spectrum
        self.shape = shape
    }
}

/// Fixed-size GPU uniform block for up to 4 simultaneous light-leak emitters (272 bytes).
public struct LightLeakUniformsGPU: Sendable {
    /// x: emitterCount (0..4), y: globalIntensity, z: isBW (0/1), w: masterSeed
    public var header: SIMD4<Float>
    public var e0: LightLeakEmitterGPU
    public var e1: LightLeakEmitterGPU
    public var e2: LightLeakEmitterGPU
    public var e3: LightLeakEmitterGPU

    public init(
        header: SIMD4<Float> = .zero,
        e0: LightLeakEmitterGPU = LightLeakEmitterGPU(),
        e1: LightLeakEmitterGPU = LightLeakEmitterGPU(),
        e2: LightLeakEmitterGPU = LightLeakEmitterGPU(),
        e3: LightLeakEmitterGPU = LightLeakEmitterGPU()
    ) {
        self.header = header
        self.e0 = e0
        self.e1 = e1
        self.e2 = e2
        self.e3 = e3
    }
}

public struct LightLeakRecipe: Sendable {
    public let emitters: [LightLeakEmitterGPU]
    public let primaryType: LightLeakEmitterType?
    public let isMultiPath: Bool

    public var isActive: Bool { !emitters.isEmpty }

    public var exifLabel: String? {
        guard let primary = primaryType else { return nil }
        if isMultiPath && emitters.count >= 2 {
            switch primary {
            case .windowOrb: return "Rear Window Orb & Edge Leak"
            case .slitBeam: return "Film-Gate Beam & Edge Leak"
            case .hingeCreep: return "Door-Hinge & Edge Leak"
            case .cornerBloom: return "Corner Flare & Veil Leak"
            case .foamSealBleed, .edgeFlameVeil: return "Multi-Path Light Leak"
            }
        }
        switch primary {
        case .foamSealBleed: return "Edge Light Bleed"
        case .slitBeam: return "Film-Gate Light Beam"
        case .cornerBloom: return "Corner Light Flare"
        case .hingeCreep: return "Door-Hinge Light Streak"
        case .windowOrb: return "Rear Window Light Orb"
        case .edgeFlameVeil: return "Edge Light Fog"
        }
    }

    public func summaryLabel(isChinese: Bool) -> String? {
        guard let primary = primaryType else { return nil }
        if isMultiPath && emitters.count >= 2 {
            return isChinese ? "复合自然漏光" : "multi-path light leak"
        }
        switch primary {
        case .foamSealBleed: return isChinese ? "边缘海绵漏光" : "edge light bleed"
        case .slitBeam: return isChinese ? "片门缝光束" : "film-gate light beam"
        case .cornerBloom: return isChinese ? "角部炽光漏光" : "corner light flare"
        case .hingeCreep: return isChinese ? "后背合页光带" : "door-hinge light streak"
        case .windowOrb: return isChinese ? "片窗圆形漏光" : "rear window light orb"
        case .edgeFlameVeil: return isChinese ? "边缘光雾渗漏" : "edge light fog"
        }
    }

    public func toGPU(isBW: Bool, seed: UInt32) -> LightLeakUniformsGPU {
        let e0 = emitters.count > 0 ? emitters[0] : LightLeakEmitterGPU()
        let e1 = emitters.count > 1 ? emitters[1] : LightLeakEmitterGPU()
        let e2 = emitters.count > 2 ? emitters[2] : LightLeakEmitterGPU()
        let e3 = emitters.count > 3 ? emitters[3] : LightLeakEmitterGPU()
        return LightLeakUniformsGPU(
            header: SIMD4<Float>(
                Float(min(emitters.count, 4)),
                emitters.isEmpty ? 0.0 : 1.0,
                isBW ? 1.0 : 0.0,
                Float(seed % 65521) + 1.0
            ),
            e0: e0,
            e1: e1,
            e2: e2,
            e3: e3
        )
    }

    public static let none = LightLeakRecipe(emitters: [], primaryType: nil, isMultiPath: false)
}

/// Dedicated Physical 35mm Film Light-Leak Engine.
/// Synthesizes 1–3 physically grounded optical emitters with continuous spectral color physics
/// (back-side orange-red base transmission, front-side white/gold/cool flares, and mixed leaks).
public enum LightLeakEngine {
    private struct RNG {
        var state: UInt64

        mutating func nextUInt64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        mutating func float(_ minVal: Float = 0, _ maxVal: Float = 1) -> Float {
            let u = Float(nextUInt64() >> 40) / Float(1 << 24)
            return minVal + u * (maxVal - minVal)
        }

        mutating func int(_ minVal: Int, _ maxVal: Int) -> Int {
            guard maxVal > minVal else { return minVal }
            let span = UInt64(maxVal - minVal + 1)
            return minVal + Int(nextUInt64() % span)
        }
    }

    /// Generates a continuous physical linear-light exposure spectrum (no fixed palette).
    /// - Back-side leaks pass through the orange-red film base (R >> G >> B), spanning deep crimson -> vermilion -> burnt orange -> amber.
    /// - Front-side leaks hit the emulsion directly (golden sunlight, incandescent cream-white, warm rose, or rare cool sky-cyan/violet).
    private static func samplePhysicalSpectrum(rng: inout RNG, allowFrontSide: Bool) -> SIMD3<Float> {
        let roll = rng.float()
        if !allowFrontSide || roll < 0.68 {
            // Back-side film-base transmission: continuous hue from deep ruby-crimson to fiery amber-gold
            let warmth = rng.float(0.0, 1.0) // 0 = deep ruby red, 0.5 = vermilion-orange, 1.0 = golden amber
            let r: Float = rng.float(0.92, 1.08)
            let g: Float = 0.07 + pow(warmth, 1.35) * 0.44 + rng.float(-0.02, 0.03)
            let b: Float = 0.012 + pow(warmth, 2.2) * 0.08 + rng.float(0.0, 0.015)
            return SIMD3<Float>(r, max(0.04, g), max(0.008, b))
        } else if roll < 0.88 {
            // Front-side warm sunlit / tungsten / rose-peach incandescent flare
            let tint = rng.float(0.0, 1.0)
            if tint < 0.55 {
                // Incandescent golden-cream / sunlight white
                let g = rng.float(0.58, 0.90)
                let b = rng.float(0.24, g * 0.82)
                return SIMD3<Float>(rng.float(0.95, 1.05), g, b)
            } else {
                // Warm magenta-rose / salmon-white shutter flare (seen on sunlit sky leaks)
                let g = rng.float(0.32, 0.58)
                let b = rng.float(0.30, 0.62)
                return SIMD3<Float>(rng.float(0.92, 1.05), g, b)
            }
        } else {
            // Rare front-side cool daylight / cyan-white / pale violet flare
            let mode = rng.float()
            if mode < 0.55 {
                // Cool daylight white-cyan flare
                return SIMD3<Float>(rng.float(0.68, 0.92), rng.float(0.82, 1.00), rng.float(0.92, 1.08))
            } else {
                // Pale lavender-violet front leak
                return SIMD3<Float>(rng.float(0.75, 0.98), rng.float(0.42, 0.66), rng.float(0.84, 1.05))
            }
        }
    }

    public static func generate(seed: UInt32, probability: Float = 0.38) -> LightLeakRecipe {
        var rng = RNG(state: UInt64(seed) &* 0xD1B54A32D192ED03 &+ 0x94D049BB133111EB)
        guard rng.float() < probability else {
            return .none
        }

        // Choose primary physical failure mode with realistic frequencies
        let typeRoll = rng.float()
        let primaryType: LightLeakEmitterType
        if typeRoll < 0.28 {
            primaryType = .foamSealBleed
        } else if typeRoll < 0.50 {
            primaryType = .cornerBloom
        } else if typeRoll < 0.70 {
            primaryType = .slitBeam
        } else if typeRoll < 0.84 {
            primaryType = .hingeCreep
        } else if typeRoll < 0.94 {
            primaryType = .edgeFlameVeil
        } else {
            primaryType = .windowOrb
        }

        let primaryEdge = rng.int(0, 3)
        var emitters: [LightLeakEmitterGPU] = []

        // Build primary emitter
        let primary = makeEmitter(type: primaryType, edge: primaryEdge, rng: &rng, scale: 1.0)
        emitters.append(primary)

        // 55% chance of a second complementary optical path (e.g., veil + hotspot, or two seal gaps, or orb + edge bleed)
        let addSecond = rng.float() < 0.55
        if addSecond {
            let secondType: LightLeakEmitterType
            let secondEdge: Int
            if primaryType == .windowOrb {
                // Rear window orb often accompanies an edge bleed on the opposite or adjacent edge
                secondType = .foamSealBleed
                secondEdge = (primaryEdge + 2) % 4
            } else if primaryType == .slitBeam {
                secondType = rng.float() < 0.6 ? .cornerBloom : .edgeFlameVeil
                secondEdge = primaryEdge
            } else if rng.float() < 0.55 {
                // Same edge secondary hotspot / veil (like two worn foam spots on one door seal)
                secondType = rng.float() < 0.5 ? .foamSealBleed : .edgeFlameVeil
                secondEdge = primaryEdge
            } else {
                // Adjacent or opposite edge secondary streak/flare
                secondType = rng.float() < 0.5 ? .slitBeam : .cornerBloom
                secondEdge = (primaryEdge + (rng.float() < 0.5 ? 1 : 2)) % 4
            }
            let secondary = makeEmitter(type: secondType, edge: secondEdge, rng: &rng, scale: rng.float(0.55, 0.92))
            emitters.append(secondary)

            // 22% chance of a subtle 3rd atmospheric light-fog veil or fine slit ray
            if rng.float() < 0.22 {
                let thirdType: LightLeakEmitterType = rng.float() < 0.65 ? .edgeFlameVeil : .slitBeam
                let thirdEdge = rng.int(0, 3)
                let tertiary = makeEmitter(type: thirdType, edge: thirdEdge, rng: &rng, scale: rng.float(0.38, 0.68))
                emitters.append(tertiary)
            }
        }

        return LightLeakRecipe(
            emitters: emitters,
            primaryType: primaryType,
            isMultiPath: emitters.count >= 2
        )
    }

    private static func makeEmitter(
        type: LightLeakEmitterType,
        edge: Int,
        rng: inout RNG,
        scale: Float
    ) -> LightLeakEmitterGPU {
        let subSeed = rng.float(1.0, 999.0)
        let allowFront = (type == .slitBeam || type == .cornerBloom || type == .edgeFlameVeil)
        let spec = samplePhysicalSpectrum(rng: &rng, allowFrontSide: allowFront)

        switch type {
        case .foamSealBleed:
            let pos = rng.float(0.10, 0.90)
            let spread = rng.float(0.07, 0.24)
            let intensity = rng.float(0.55, 1.55) * scale
            let hardness = rng.float(0.30, 0.78) // semi-crisp baffle cutoff vs soft edge
            let turb = rng.float(0.25, 0.65)
            return LightLeakEmitterGPU(
                geom0: SIMD4<Float>(Float(type.rawValue), Float(edge), pos, spread),
                geom1: SIMD4<Float>(0.0, intensity, rng.float(0.35, 0.85), subSeed),
                spectrum: SIMD4<Float>(spec.x, spec.y, spec.z, turb),
                shape: SIMD4<Float>(rng.float(0.35, 0.75), hardness, rng.float(0.0, 1.0), 0)
            )

        case .slitBeam:
            // Soft optical film-gate / shutter-slit beam (natural ±10° max tilt, never a sharp lightsaber)
            let pos = rng.float(0.08, 0.92)
            let spread = rng.float(0.045, 0.115) // wider feathered beam half-width
            let angle = rng.float(-0.18, 0.18)   // natural slit / shutter ray angle (±10° max)
            let reach = rng.float(0.45, 1.05)    // how far into the frame the beam reaches
            let intensity = rng.float(0.65, 1.60) * scale
            let turb = rng.float(0.28, 0.62)
            return LightLeakEmitterGPU(
                geom0: SIMD4<Float>(Float(type.rawValue), Float(edge), pos, spread),
                geom1: SIMD4<Float>(angle, intensity, reach, subSeed),
                spectrum: SIMD4<Float>(spec.x, spec.y, spec.z, turb),
                shape: SIMD4<Float>(rng.float(0.0, 1.0), rng.float(0.3, 0.8), rng.float(0.25, 0.85), 0)
            )

        case .cornerBloom:
            let cornerIdx = edge // 0=TL, 1=TR, 2=BL, 3=BR
            let spread = rng.float(0.14, 0.34)
            let stretch = rng.float(0.55, 1.85) // <1 vertical stretch, >1 horizontal stretch
            let intensity = rng.float(0.65, 1.75) * scale
            let turb = rng.float(0.28, 0.65)
            return LightLeakEmitterGPU(
                geom0: SIMD4<Float>(Float(type.rawValue), Float(cornerIdx), rng.float(0.0, 1.0), spread),
                geom1: SIMD4<Float>(rng.float(-0.25, 0.25), intensity, stretch, subSeed),
                spectrum: SIMD4<Float>(spec.x, spec.y, spec.z, turb),
                shape: SIMD4<Float>(rng.float(0.3, 0.9), rng.float(0.3, 0.8), rng.float(0.0, 1.0), 0)
            )

        case .hingeCreep:
            // Vertical/horizontal hinge column strictly in outer thirds (matches real camera door hinge placement)
            let pos = rng.float() < 0.5 ? rng.float(0.06, 0.26) : rng.float(0.74, 0.94)
            let spread = rng.float(0.045, 0.14)
            let angle = rng.float(-0.055, 0.055) // nearly parallel to frame edge
            let intensity = rng.float(0.58, 1.50) * scale
            let turb = rng.float(0.30, 0.70)
            return LightLeakEmitterGPU(
                geom0: SIMD4<Float>(Float(type.rawValue), Float(edge), pos, spread),
                geom1: SIMD4<Float>(angle, intensity, rng.float(0.55, 1.05), subSeed),
                spectrum: SIMD4<Float>(spec.x, spec.y, spec.z, turb),
                shape: SIMD4<Float>(rng.float(0.25, 0.65), rng.float(0.3, 0.8), rng.float(0.0, 1.0), 0)
            )

        case .windowOrb:
            // Glowing circular/slightly elliptical orb near an edge (rear film-reminder window leak)
            let cx = rng.float(0.18, 0.82)
            let cy = rng.float() < 0.5 ? rng.float(0.07, 0.22) : rng.float(0.78, 0.93)
            let radius = rng.float(0.055, 0.115)
            let intensity = rng.float(0.85, 1.70) * scale
            return LightLeakEmitterGPU(
                geom0: SIMD4<Float>(Float(type.rawValue), Float(edge), cx, radius),
                geom1: SIMD4<Float>(rng.float(-0.2, 0.2), intensity, cy, subSeed),
                spectrum: SIMD4<Float>(spec.x, spec.y, spec.z, rng.float(0.15, 0.35)),
                shape: SIMD4<Float>(rng.float(0.85, 1.18), rng.float(0.55, 0.85), rng.float(0.0, 1.0), 0)
            )

        case .edgeFlameVeil:
            // Broad dreamy atmospheric fog washing across one side/corner
            let pos = rng.float(0.15, 0.85)
            let spread = rng.float(0.22, 0.45)
            let intensity = rng.float(0.28, 0.78) * scale
            let turb = rng.float(0.35, 0.75)
            return LightLeakEmitterGPU(
                geom0: SIMD4<Float>(Float(type.rawValue), Float(edge), pos, spread),
                geom1: SIMD4<Float>(rng.float(-0.2, 0.2), intensity, rng.float(0.45, 0.95), subSeed),
                spectrum: SIMD4<Float>(spec.x, spec.y, spec.z, turb),
                shape: SIMD4<Float>(rng.float(0.4, 0.85), rng.float(0.2, 0.5), rng.float(0.0, 1.0), 0)
            )
        }
    }
}
