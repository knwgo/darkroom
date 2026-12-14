import Foundation
import simd

// MARK: - Physical 35mm Light-Leak Model
//
// A light leak is modelled as *camera-fixed* light sources (worn door seals, a film-counter
// window, a loose rivet, the lens mount, the film-rail light traps) whose light reaches the
// film inside the chamber, scatters, and is integrated over the time each frame sat behind
// the gate. The GPU renders the resulting exposure field at low resolution, convolves it
// with a multi-scale scattering PSF (plus an optional film-advance smear), and the main
// kernel adds it to scene exposure *before* the film curve / LUT / grain / halation, with
// per-layer emulsion saturation so the colour emerges as white core → yellow → orange → red.
//
// Coordinates are "canonical camera" coordinates: u runs along the film-transport (long)
// axis, v across it; the gate is u,v ∈ [0,1]. Distances in the shaders are measured in
// frame-height units (P = (u·aspect, v)).

/// Physical leak source kinds.
public enum LightLeakSourceKind: Int32, CaseIterable, Sendable {
    case sealGap = 0       // Worn foam light-seal / door gap: a line of irregular openings
    case pinhole = 1       // Film-counter window, rivet or screw hole: a spot + grazing cone
    case mountFlare = 2    // Lens-mount / mirror-box leak hitting the emulsion side: broad soft glow
    case perforation = 3   // Light trap along the film rails, modulated by sprocket holes
    case loadingFog = 4    // Roll-end fog from loading in light (fixed to the film strip)
}

/// GPU-ready single leak source (80 bytes).
public struct LightLeakSourceGPU: Sendable, Equatable {
    /// a.uv, b.uv — segment endpoints (seal / perforation), centre + aim point (pinhole),
    /// centre + (alongAxis, acrossAxis) radii (mount flare), (s0, λ-edge, -, -) for loading fog.
    public var p0: SIMD4<Float>
    /// kind, intensity (linear exposure, 0.18 = mid grey), penetration λ, fan-out
    public var p1: SIMD4<Float>
    /// emulsion-layer transmission R, G, B, integer noise seed
    public var p2: SIMD4<Float>
    /// gapFreq, gapThreshold, gapSharpness, flicker
    public var p3: SIMD4<Float>
    /// width / radius, rotation, edgeBias, reserved
    public var p4: SIMD4<Float>

    public init(p0: SIMD4<Float> = .zero, p1: SIMD4<Float> = .zero, p2: SIMD4<Float> = .zero,
                p3: SIMD4<Float> = .zero, p4: SIMD4<Float> = .zero) {
        self.p0 = p0; self.p1 = p1; self.p2 = p2; self.p3 = p3; self.p4 = p4
    }

    public var kind: LightLeakSourceKind { LightLeakSourceKind(rawValue: Int32(p1.x.rounded())) ?? .sealGap }
    public var intensity: Float { p1.y }
    public var transmission: SIMD3<Float> { SIMD3<Float>(p2.x, p2.y, p2.z) }
}

/// GPU uniform block shared by the leak-field kernels and the main kernel (592 bytes).
public struct LightLeakFieldGPU: Sendable {
    /// sourceCount, aspect (long/short of the frame), domain margin, isBW
    public var h0: SIMD4<Float>
    /// dwell weight of frame k+1, k, k-1 (film shifted by −1, 0, +1 pitches), pitch (u units)
    public var h1: SIMD4<Float>
    /// stripPosition (frameIndex·pitch), transportSign, smearLength (u units), smearDecay
    public var h2: SIMD4<Float>
    /// scattering PSF weights for the 4 blur scales
    public var h3: SIMD4<Float>
    /// blurScale, globalGain, enabled, seed
    public var h4: SIMD4<Float>
    /// occluder: angle, offset, penumbra, residual (residual >= 1 → no occluder)
    public var h5: SIMD4<Float>
    /// occluder noise amplitude, occluder noise frequency, emulsion shoulder knee, reserved
    public var h6: SIMD4<Float>
    public var s0: LightLeakSourceGPU
    public var s1: LightLeakSourceGPU
    public var s2: LightLeakSourceGPU
    public var s3: LightLeakSourceGPU
    public var s4: LightLeakSourceGPU
    public var s5: LightLeakSourceGPU

    public static let maxSources = 6

    public init() {
        h0 = .zero; h1 = .zero; h2 = .zero; h3 = .zero; h4 = .zero
        h5 = SIMD4<Float>(0, 0, 0.01, 1); h6 = SIMD4<Float>(0, 0, 0.55, 0)
        s0 = .init(); s1 = .init(); s2 = .init(); s3 = .init(); s4 = .init(); s5 = .init()
    }
}

/// Identifies where a print sits on a roll shot by one (possibly leaky) camera.
public struct LightLeakRollContext: Sendable, Equatable {
    public let rollSeed: UInt64
    public let frameIndex: Int

    public init(rollSeed: UInt64, frameIndex: Int) {
        self.rollSeed = rollSeed
        self.frameIndex = max(0, frameIndex)
    }

    /// Stable camera identity derived from the roll's UUID (FNV-1a over its bytes).
    public init(rollID: UUID, frameIndex: Int) {
        var h: UInt64 = 0xCBF29CE484222325
        let u = rollID.uuid
        for b in [u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7, u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15] {
            h ^= UInt64(b)
            h = h &* 0x100000001B3
        }
        self.init(rollSeed: h, frameIndex: frameIndex)
    }
}

public struct LightLeakRecipe: Sendable {
    public let sources: [LightLeakSourceGPU]
    /// Dwell weights for film shifted by −1, 0, +1 frame pitches.
    public let dwell: SIMD3<Float>
    public let transportSign: Float
    public let stripPosition: Float
    public let smearLength: Float
    public let smearDecay: Float
    public let blurScale: Float
    public let psfWeights: SIMD4<Float>
    public let occluder: SIMD4<Float>
    public let occluderNoise: SIMD2<Float>
    public let seed: UInt32

    public init(
        sources: [LightLeakSourceGPU],
        dwell: SIMD3<Float>,
        transportSign: Float,
        stripPosition: Float,
        smearLength: Float,
        smearDecay: Float,
        blurScale: Float,
        psfWeights: SIMD4<Float>,
        occluder: SIMD4<Float>,
        occluderNoise: SIMD2<Float>,
        seed: UInt32
    ) {
        self.sources = sources
        self.dwell = dwell
        self.transportSign = transportSign
        self.stripPosition = stripPosition
        self.smearLength = smearLength
        self.smearDecay = smearDecay
        self.blurScale = blurScale
        self.psfWeights = psfWeights
        self.occluder = occluder
        self.occluderNoise = occluderNoise
        self.seed = seed
    }

    public var isActive: Bool { !sources.isEmpty }
    public var hasSmear: Bool { smearLength > 0.001 }

    public var primaryKind: LightLeakSourceKind? {
        sources.max(by: { $0.intensity < $1.intensity })?.kind
    }

    public var peakIntensity: Float { sources.map(\.intensity).max() ?? 0 }

    public var isMultiPath: Bool { sources.count >= 2 }

    public var exifLabel: String? {
        guard let primary = primaryKind else { return nil }
        var base: String
        switch primary {
        case .sealGap: base = "Door Seal Leak"
        case .pinhole: base = "Pinhole Leak"
        case .mountFlare: base = "Lens Mount Leak"
        case .perforation: base = "Sprocket Rail Leak"
        case .loadingFog: base = "Roll-End Fog"
        }
        if isMultiPath { base = "Multi-Path " + base }
        if hasSmear { base += " + Advance Streak" }
        return base
    }

    public func summaryLabel(isChinese: Bool) -> String? {
        guard let primary = primaryKind else { return nil }
        if isMultiPath {
            return isChinese ? "复合自然漏光" : "multi-path light leak"
        }
        let base: String
        switch primary {
        case .sealGap: base = isChinese ? "后盖密封条漏光" : "door seal leak"
        case .pinhole: base = isChinese ? "针孔漏光" : "pinhole leak"
        case .mountFlare: base = isChinese ? "卡口漏光" : "lens mount leak"
        case .perforation: base = isChinese ? "齿孔导轨漏光" : "sprocket rail leak"
        case .loadingFog: base = isChinese ? "卷首跑光" : "roll-end fog"
        }
        if hasSmear { return base + (isChinese ? " · 过片拖影" : " · advance streak") }
        return base
    }

    /// Builds the GPU uniform block. `aspect` is long/short of the uncropped source frame.
    public func toGPU(isBW: Bool, aspect: Float, margin: Float = LightLeakEngine.fieldMargin) -> LightLeakFieldGPU {
        var g = LightLeakFieldGPU()
        let n = min(sources.count, LightLeakFieldGPU.maxSources)
        g.h0 = SIMD4<Float>(Float(n), max(1.0, aspect), margin, isBW ? 1 : 0)
        g.h1 = SIMD4<Float>(dwell.x, dwell.y, dwell.z, LightLeakEngine.framePitch)
        g.h2 = SIMD4<Float>(stripPosition, transportSign, smearLength, smearDecay)
        g.h3 = psfWeights
        g.h4 = SIMD4<Float>(blurScale, 1.0, isActive ? 1 : 0, Float(seed % 65521))
        g.h5 = occluder
        g.h6 = SIMD4<Float>(occluderNoise.x, occluderNoise.y, 0.55, 0)
        let s = sources + Array(repeating: LightLeakSourceGPU(), count: LightLeakFieldGPU.maxSources)
        g.s0 = s[0]; g.s1 = s[1]; g.s2 = s[2]; g.s3 = s[3]; g.s4 = s[4]; g.s5 = s[5]
        return g
    }

    public static let none = LightLeakRecipe(
        sources: [], dwell: SIMD3<Float>(0, 1, 0), transportSign: 1, stripPosition: 0,
        smearLength: 0, smearDecay: 0, blurScale: 1, psfWeights: SIMD4<Float>(0.25, 0.25, 0.25, 0.25),
        occluder: SIMD4<Float>(0, 0, 0.01, 1), occluderNoise: .zero, seed: 0
    )
}

// MARK: - Generator

public enum LightLeakEngine {
    /// 35mm frame pitch (38 mm) in units of the 36 mm frame width.
    public static let framePitch: Float = 38.0 / 36.0
    /// Extra margin (in frame units) rendered around the gate so off-frame light can scatter in.
    public static let fieldMargin: Float = 0.22

    struct RNG {
        var state: UInt64
        init(_ seed: UInt64) { state = seed &* 0xD1B54A32D192ED03 &+ 0x94D049BB133111EB }

        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func float(_ lo: Float = 0, _ hi: Float = 1) -> Float {
            lo + Float(next() >> 40) / Float(1 << 24) * (hi - lo)
        }
        mutating func chance(_ p: Float) -> Bool { float() < p }
        /// Standard normal (Box–Muller).
        mutating func normal() -> Float {
            let u1 = max(1e-7, float()), u2 = float()
            return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
        }
        /// Log-normal with given median and log-σ, clamped.
        mutating func logNormal(median: Float, sigma: Float, _ lo: Float, _ hi: Float) -> Float {
            min(hi, max(lo, median * exp(sigma * normal())))
        }
        mutating func pick<T>(_ items: [(T, Float)]) -> T {
            let total = items.reduce(0) { $0 + $1.1 }
            var r = float(0, total)
            for (item, w) in items {
                if r < w { return item }
                r -= w
            }
            return items[items.count - 1].0
        }
        mutating func seed16() -> Float { Float(next() % 60000) + 1 }
    }

    // MARK: Camera profile (fixed per roll)

    struct Defect {
        var kind: LightLeakSourceKind
        var p0: SIMD4<Float>
        var lambda: Float
        var fan: Float
        var gap: SIMD4<Float>       // freq, threshold, sharpness, flicker
        var p4: SIMD4<Float>
        var stops: Float            // typical exposure in stops over mid grey
        var emulsionSide: Bool
        var seed: Float
    }

    struct CameraProfile {
        var transportSign: Float
        var defects: [Defect]
    }

    static func cameraProfile(rollSeed: UInt64) -> CameraProfile {
        var rng = RNG(rollSeed ^ 0x5A17_C0DE_F11E_0001)
        let sign: Float = rng.chance(0.5) ? 1 : -1
        let count = rng.pick([(1, Float(0.50)), (2, 0.35), (3, 0.15)])
        var defects: [Defect] = []
        for _ in 0..<count {
            let kind = rng.pick([
                (LightLeakSourceKind.sealGap, Float(0.61)),
                (.pinhole, 0.17),
                (.perforation, 0.14),
                (.mountFlare, 0.08)
            ])
            defects.append(makeDefect(kind: kind, rng: &rng))
        }
        return CameraProfile(transportSign: sign, defects: defects)
    }

    static func makeDefect(kind: LightLeakSourceKind, rng: inout RNG) -> Defect {
        let seed = rng.seed16()
        switch kind {
        case .sealGap:
            let gap = SIMD4<Float>(
                rng.logNormal(median: 3.6, sigma: 0.50, 1.2, 11),   // openings per frame height
                rng.float(0.0, 0.42),                              // gap threshold
                rng.float(0.55, 1.9),                              // opening sharpness
                rng.float(0.18, 0.58)                              // flicker
            )
            let lambda = rng.logNormal(median: 0.24, sigma: 0.55, 0.08, 0.85)
            let fan = rng.logNormal(median: 0.95, sigma: 0.65, 0.15, 4.2)
            let p0: SIMD4<Float>
            if rng.chance(0.72) {
                // Door hinge / latch seal: runs across the film near a short side of the gate
                let left = rng.chance(0.5)
                let u: Float
                if rng.chance(0.35) {
                    // Hinge seam casting a vertical band inside the outer quarter of the frame
                    u = left ? rng.float(0.02, 0.22) : rng.float(0.78, 0.98)
                } else {
                    // Door latch / outer edge seal right at or just outside the gate
                    u = left ? rng.float(-0.14, 0.04) : rng.float(0.96, 1.14)
                }
                let v0 = rng.float(-0.20, 0.35), v1 = rng.float(0.65, 1.20)
                let tilt = rng.float(-0.07, 0.07)
                p0 = SIMD4<Float>(u - tilt, v0, u + tilt, v1)
            } else {
                // Film-rail light-trap channel along a long edge.
                let top = rng.chance(0.5)
                let v = top ? rng.float(-0.08, 0.04) : rng.float(0.96, 1.08)
                let u0 = rng.float(-0.25, 0.55)
                let len = rng.float(0.40, 1.25)
                let tilt = rng.float(-0.04, 0.04)
                p0 = SIMD4<Float>(u0, v - tilt, u0 + len, v + tilt)
            }
            return Defect(kind: kind, p0: p0, lambda: lambda, fan: fan, gap: gap, p4: .zero,
                          stops: rng.float(1.6, 4.0), emulsionSide: rng.chance(0.05), seed: seed)

        case .pinhole:
            // Counter window / loose rivet: positioned near outer frame perimeter (never dead-center)
            let c: SIMD2<Float>
            if rng.chance(0.55) {
                let top = rng.chance(0.5)
                c = SIMD2<Float>(rng.float(0.08, 0.92), top ? rng.float(0.03, 0.22) : rng.float(0.78, 0.97))
            } else {
                let left = rng.chance(0.5)
                c = SIMD2<Float>(left ? rng.float(-0.05, 0.20) : rng.float(0.80, 1.05), rng.float(0.10, 0.90))
            }
            // Aim roughly inward toward the frame with organic angular spread
            let inward = SIMD2<Float>(0.5 - c.x, 0.5 - c.y)
            let baseAng = atan2(inward.y, inward.x)
            let ang = baseAng + rng.float(-0.85, 0.85)
            let aim = c + SIMD2<Float>(cos(ang), sin(ang))
            let radius = rng.logNormal(median: 0.065, sigma: 0.45, 0.022, 0.18)
            return Defect(kind: kind, p0: SIMD4<Float>(c.x, c.y, aim.x, aim.y),
                          lambda: rng.logNormal(median: 0.26, sigma: 0.50, 0.08, 0.75),
                          fan: rng.float(0.20, 0.85),
                          gap: SIMD4<Float>(0, 0, 0, rng.float(0.15, 0.5)),
                          p4: SIMD4<Float>(radius, 0, 0, 0),
                          stops: rng.float(1.8, 4.4), emulsionSide: rng.chance(0.08), seed: seed)

        case .mountFlare:
            // Emulsion-side glow entering from the mirror box near one gate edge.
            let edge = Int(rng.float(0, 4))
            let along = rng.float(0.1, 0.9)
            let inset = rng.float(-0.12, 0.12)
            let c: SIMD2<Float>
            let rot: Float
            switch edge {
            case 0: c = SIMD2(inset, along); rot = .pi / 2
            case 1: c = SIMD2(1 - inset, along); rot = .pi / 2
            case 2: c = SIMD2(along, inset); rot = 0
            default: c = SIMD2(along, 1 - inset); rot = 0
            }
            let axes = SIMD2<Float>(rng.float(0.18, 0.75), rng.float(0.06, 0.30))
            return Defect(kind: kind, p0: SIMD4<Float>(c.x, c.y, axes.x, axes.y), lambda: 0, fan: 0,
                          gap: SIMD4<Float>(rng.float(1.5, 4), 0, rng.float(0.6, 1.3), rng.float(0.2, 0.6)),
                          p4: SIMD4<Float>(0, rot + rng.float(-0.25, 0.25), 0, 0),
                          stops: rng.float(0.5, 3.0), emulsionSide: rng.chance(0.55), seed: seed)

        case .perforation:
            let top = rng.chance(0.5)
            let v: Float = top ? -0.01 : 1.01
            let u0 = rng.float(-0.15, 0.35)
            return Defect(kind: kind, p0: SIMD4<Float>(u0, v, u0 + rng.float(0.55, 1.25), v),
                          lambda: rng.logNormal(median: 0.11, sigma: 0.45, 0.045, 0.28),
                          fan: rng.float(0.12, 0.55),
                          gap: SIMD4<Float>(rng.float(1.5, 4.5), rng.float(0.0, 0.32), rng.float(0.6, 1.4), rng.float(0.12, 0.38)),
                          p4: .zero, stops: rng.float(2.0, 4.4), emulsionSide: false, seed: seed)

        case .loadingFog:
            return Defect(kind: kind, p0: .zero, lambda: 0.6, fan: 0, gap: .zero, p4: .zero,
                          stops: 4, emulsionSide: false, seed: seed)
        }
    }

    /// Relative time a given frame sat in the gate (stable per roll).
    static func dwell(rollSeed: UInt64, frame: Int) -> Float {
        var rng = RNG(rollSeed &+ UInt64(bitPattern: Int64(frame)) &* 0x2545F4914F6CDD1D)
        return rng.logNormal(median: 1.0, sigma: 0.9, 0.05, 8)
    }

    // MARK: Spectrum (three-layer emulsion transmission)

    /// Per-layer exposure weights. Base-side leaks pass the antihalation backing and reach the
    /// red-sensitive layer first (R ≫ G ≫ B); emulsion-side leaks are closer to the source colour.
    static func transmission(emulsionSide: Bool, rng: inout RNG) -> SIMD3<Float> {
        if !emulsionSide {
            let g = rng.logNormal(median: 0.14, sigma: 0.48, 0.04, 0.42)
            let b = g * rng.logNormal(median: 0.11, sigma: 0.50, 0.02, 0.30)
            return SIMD3<Float>(1, g, b)
        }
        if rng.chance(0.90) {
            let g = rng.float(0.38, 0.76)
            return SIMD3<Float>(1, g, g * rng.float(0.32, 0.72))
        }
        // Rare cool daylight leak through the lens mount
        return SIMD3<Float>(rng.float(0.65, 0.9), rng.float(0.85, 1.0), 1)
    }

    // MARK: Recipe

    /// - Parameters:
    ///   - seed: per-print randomness (one-of-one).
    ///   - probability: chance that this print shows a leak at all.
    ///   - roll: roll / frame identity. Defect locations stay fixed for a roll (same leaky
    ///     camera); without a roll every print gets a fresh random camera.
    public static func generate(seed: UInt32, probability: Float = 0.38, roll: LightLeakRollContext? = nil) -> LightLeakRecipe {
        var rng = RNG(UInt64(seed) ^ 0x1EAC_0000_0000_0001)
        let leakRoll = rng.float()
        let fogRoll = rng.float()

        let rollSeed = roll?.rollSeed ?? rng.next()
        let frame = roll?.frameIndex ?? 8
        let profile = cameraProfile(rollSeed: rollSeed)

        // Roll-end fog only on the first frames of a real roll context.
        let fogChance: Float
        switch (roll != nil, frame) {
        case (true, 0): fogChance = 0.40
        case (true, 1): fogChance = 0.22
        case (true, 2): fogChance = 0.08
        default: fogChance = 0
        }
        let hasFog = fogRoll < fogChance
        let hasLeak = leakRoll < probability
        guard hasLeak || hasFog else { return .none }

        // Per-print exposure of the leak: most are subtle, a few are blown out.
        let printGainStops = rng.normal() * 0.95

        var sources: [LightLeakSourceGPU] = []
        if hasLeak {
            var active = profile.defects.filter { _ in rng.chance(0.72) }
            if active.isEmpty { active = [profile.defects[Int(rng.float(0, Float(profile.defects.count))) % profile.defects.count]] }
            for d in active {
                let stops = d.stops + printGainStops + rng.normal() * 0.35
                let intensity = 0.18 * pow(2, min(6.5, max(-1.5, stops)))
                let t = transmission(emulsionSide: d.emulsionSide, rng: &rng)
                sources.append(LightLeakSourceGPU(
                    p0: d.p0,
                    p1: SIMD4<Float>(Float(d.kind.rawValue), intensity, d.lambda * rng.float(0.85, 1.2), d.fan),
                    p2: SIMD4<Float>(t.x, t.y, t.z, d.seed),
                    p3: d.gap,
                    p4: d.p4
                ))
            }
        }
        if hasFog {
            let t = transmission(emulsionSide: false, rng: &rng)
            let s0 = rng.float(0.0, 0.6)                          // fully fogged leader length (u units)
            let lambda = rng.logNormal(median: 0.45, sigma: 0.45, 0.15, 1.4)
            sources.append(LightLeakSourceGPU(
                p0: SIMD4<Float>(s0, rng.float(0.05, 0.25), 0, 0),
                p1: SIMD4<Float>(Float(LightLeakSourceKind.loadingFog.rawValue), 0.18 * pow(2, rng.float(3.5, 6.5)), lambda, 0),
                p2: SIMD4<Float>(t.x, t.y, t.z, rng.seed16()),
                p3: SIMD4<Float>(rng.float(1.0, 3.0), 0, 0, rng.float(0.2, 0.5)),
                p4: SIMD4<Float>(0, 0, rng.float(0.0, 0.8), 0)
            ))
        }
        sources = Array(sources.prefix(LightLeakFieldGPU.maxSources))

        // Neighbouring frames' dwell: light that hit this stretch of film while it sat
        // up/down-stream of the gate (gives continuity across adjacent frames).
        let dCur = dwell(rollSeed: rollSeed, frame: frame)
        let dPrev = dwell(rollSeed: rollSeed, frame: frame - 1)
        let dNext = dwell(rollSeed: rollSeed, frame: frame + 1)
        let dwellW = SIMD3<Float>(min(2.5, dNext / dCur), 1, min(2.5, dPrev / dCur)) * rng.float(0.6, 1.0)
        let dwellVec = SIMD3<Float>(dwellW.x, 1, dwellW.z)

        // Film advanced while light was leaking → one-sided streak along transport.
        let smear: Float = rng.chance(0.28) ? rng.logNormal(median: 0.14, sigma: 0.8, 0.02, 0.7) : 0
        let smearDecay = rng.float(0.0, 3.0)

        // Scattering character: crisp (forward-scatter dominated) vs. milky.
        let crisp = rng.float()
        var w = SIMD4<Float>(0.40 * (crisp + 0.15), 0.30, 0.22, 0.20 * (1.25 - crisp))
        w /= (w.x + w.y + w.z + w.w)
        let blurScale = rng.logNormal(median: 1.0, sigma: 0.4, 0.5, 2.0)

        // Occasional crisp shadow cast by the pressure plate / gate rail / shutter curtain.
        var occ = SIMD4<Float>(0, 0, 0.01, 1)
        var occNoise = SIMD2<Float>(0, 0)
        if rng.chance(0.22) {
            let axisAligned = rng.chance(0.7)
            let base: Float = rng.chance(0.5) ? 0 : .pi / 2
            let angle = axisAligned ? base + rng.float(-0.12, 0.12) : rng.float(0, 2 * .pi)
            occ = SIMD4<Float>(angle, rng.float(-0.35, 0.35), rng.logNormal(median: 0.012, sigma: 0.6, 0.003, 0.05), rng.float(0.08, 0.5))
            occNoise = SIMD2<Float>(rng.float(0.0, 0.012), rng.float(3, 12))
        }

        return LightLeakRecipe(
            sources: sources,
            dwell: dwellVec,
            transportSign: profile.transportSign,
            stripPosition: Float(frame) * framePitch,
            smearLength: smear,
            smearDecay: smearDecay,
            blurScale: blurScale,
            psfWeights: w,
            occluder: occ,
            occluderNoise: occNoise,
            seed: seed
        )
    }
}
