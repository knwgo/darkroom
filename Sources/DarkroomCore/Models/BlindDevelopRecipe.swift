import Foundation
import simd

public struct BlindDevelopRecipe: Sendable {
    public let editionNumber: Int
    public let seed: UInt32

    // 1. Light Leak (independent)
    public let leakStyle: Int         // 0=edgeBleed, 1=cornerFlare, 2=filmGateBand, 3=dualToneWash
    public let leakIntensity: Float   // 0 = none, else 0.16...0.88
    public let leakEdge: Int          // 0...3
    public let leakPos: Float         // 0.08...0.92
    public let leakSpread: Float      // 0.07...0.30
    public let leakAngle: Float       // radians
    public let leakColor: SIMD3<Float>
    public let leakColor2: SIMD3<Float>

    // 2. Dust Specks (independent)
    public let dustCount: Int         // 0 = none, else 1...24
    public let dustScale: Float       // 0.65...1.75
    public let dustOpacity: Float     // 0.38...0.85
    public let dustBrightRatio: Float // 0.15...0.90

    // 3. Micro Fibers / Hair (independent)
    public let fiberCount: Int        // 0 = none, else 1...4
    public let fiberLengthScale: Float // 0.6...2.2
    public let fiberOpacity: Float    // 0.38...0.80

    // 4. Uneven Development (independent)
    public let unevenStyle: Int       // 0=cloudMottling, 1=directionalSurge, 2=offCenterVignette
    public let unevenStrength: Float  // 0 = none, else 0.03...0.16
    public let unevenFreq: Float      // 1.4...3.8
    public let unevenAngle: Float     // 0...2pi

    // 5. Film Scratches (independent)
    public let scratchCount: Int      // 0 = none, else 1...2
    public let scratchIntensity: Float // 0.10...0.38
    public let scratchHorizontal: Bool

    public var isCleanBath: Bool {
        leakIntensity <= 0.001 &&
        dustCount == 0 &&
        fiberCount == 0 &&
        unevenStrength <= 0.001 &&
        scratchCount == 0
    }

    public var formattedEdition: String {
        String(format: "#%04d", editionNumber)
    }

    public var formattedSeed: String {
        let hex = String(format: "%08X", seed)
        let idx = hex.index(hex.startIndex, offsetBy: 4)
        return "\(hex[..<idx])-\(hex[idx...])"
    }

    public func summary(isChinese: Bool) -> String {
        if isCleanBath {
            return isChinese ? "完美冲印 · 无额外瑕疵" : "Clean Bath · Flawless Print"
        }

        var parts: [String] = []

        if leakIntensity > 0.001 {
            let styleStr: String
            switch leakStyle {
            case 1: styleStr = isChinese ? "角部漏光" : "corner light flare"
            case 2: styleStr = isChinese ? "片门光带漏光" : "film-gate light band"
            case 3: styleStr = isChinese ? "双色漏光" : "dual-tone light wash"
            default: styleStr = isChinese ? "边缘漏光" : "edge light bleed"
            }
            parts.append(styleStr)
        }

        if dustCount > 0 {
            parts.append(isChinese ? "\(dustCount) 粒微尘" : "\(dustCount) dust speck\(dustCount > 1 ? "s" : "")")
        }

        if fiberCount > 0 {
            parts.append(isChinese ? "\(fiberCount) 根微纤维" : "\(fiberCount) micro fiber\(fiberCount > 1 ? "s" : "")")
        }

        if unevenStrength > 0.001 {
            let unevenStr: String
            switch unevenStyle {
            case 1: unevenStr = isChinese ? "边缘显影渐变" : "directional bath surge"
            case 2: unevenStr = isChinese ? "自然暗角不均" : "off-center bath falloff"
            default: unevenStr = isChinese ? "轻微显影斑驳" : "mottled uneven bath"
            }
            parts.append(unevenStr)
        }

        if scratchCount > 0 {
            parts.append(isChinese ? "断续划痕" : "intermittent scratch")
        }

        return parts.joined(separator: " · ")
    }

    public var exifStamp: String {
        "darkroom One-of-One Print \(formattedEdition) | Seed \(formattedSeed) | \(summary(isChinese: false))"
    }

    // MARK: - Orthogonal Deterministic Generator (SplitMix64)

    public static func generate(
        editionNumber: Int,
        seed: UInt32 = UInt32.random(in: 1...UInt32.max)
    ) -> BlindDevelopRecipe {
        var state = UInt64(seed) &* 0x9E3779B97F4A7C15 &+ 0xBF58476D1CE4E5B9

        func nextUInt64() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        func nextFloat(_ minVal: Float = 0, _ maxVal: Float = 1) -> Float {
            let u = Float(nextUInt64() >> 40) / Float(1 << 24)
            return minVal + u * (maxVal - minVal)
        }

        func nextInt(_ minVal: Int, _ maxVal: Int) -> Int {
            guard maxVal > minVal else { return minVal }
            let span = UInt64(maxVal - minVal + 1)
            return minVal + Int(nextUInt64() % span)
        }

        let palettes: [SIMD3<Float>] = [
            SIMD3<Float>(0.96, 0.16, 0.08), // Ruby Red
            SIMD3<Float>(1.00, 0.42, 0.10), // Tangerine Orange
            SIMD3<Float>(1.00, 0.68, 0.22), // Amber Gold
            SIMD3<Float>(0.98, 0.48, 0.44), // Warm Peach-Magenta
            SIMD3<Float>(1.00, 0.84, 0.56)  // Pale Straw
        ]

        // 1. Light Leak (orthogonal, p = 0.38)
        let hasLeak = nextFloat() < 0.38
        let leakStyle = nextInt(0, 3)
        let leakIntensity: Float = hasLeak ? (0.16 + pow(nextFloat(), 1.35) * 0.72) : 0
        let leakEdge = nextInt(0, 3)
        let leakPos = nextFloat(0.08, 0.92)
        let leakSpread = nextFloat(0.07, 0.30)
        let leakAngle = nextFloat(-0.65, 0.65)
        let idx1 = nextInt(0, palettes.count - 1)
        var idx2 = nextInt(0, palettes.count - 1)
        if idx2 == idx1 { idx2 = (idx1 + 1) % palettes.count }
        let leakColor = palettes[idx1]
        let leakColor2 = palettes[idx2]

        // 2. Dust Specks (orthogonal, p = 0.35, 1...7 skewed low)
        let hasDust = nextFloat() < 0.35
        let dustCount = hasDust ? (1 + Int(pow(nextFloat(), 1.6) * 6.0)) : 0
        let dustScale = nextFloat(0.65, 1.20)
        let dustOpacity = nextFloat(0.35, 0.72)
        let dustBrightRatio = nextFloat(0.15, 0.90)

        // 3. Micro Fibers (orthogonal, p = 0.35)
        let hasFiber = nextFloat() < 0.35
        let fiberCount = hasFiber ? nextInt(1, 4) : 0
        let fiberLengthScale = nextFloat(0.6, 2.2)
        let fiberOpacity = nextFloat(0.38, 0.80)

        // 4. Uneven Development (orthogonal, p = 0.45)
        let hasUneven = nextFloat() < 0.45
        let unevenStyle = nextInt(0, 2)
        let unevenStrength: Float = hasUneven ? nextFloat(0.03, 0.16) : 0
        let unevenFreq = nextFloat(1.4, 3.8)
        let unevenAngle = nextFloat(0, Float.pi * 2.0)

        // 5. Film Scratches (orthogonal, p = 0.16)
        let hasScratch = nextFloat() < 0.16
        let scratchCount = hasScratch ? nextInt(1, 2) : 0
        let scratchIntensity = hasScratch ? nextFloat(0.10, 0.38) : 0
        let scratchHorizontal = nextFloat() < 0.35

        return BlindDevelopRecipe(
            editionNumber: editionNumber,
            seed: seed,
            leakStyle: leakStyle,
            leakIntensity: leakIntensity,
            leakEdge: leakEdge,
            leakPos: leakPos,
            leakSpread: leakSpread,
            leakAngle: leakAngle,
            leakColor: leakColor,
            leakColor2: leakColor2,
            dustCount: dustCount,
            dustScale: dustScale,
            dustOpacity: dustOpacity,
            dustBrightRatio: dustBrightRatio,
            fiberCount: fiberCount,
            fiberLengthScale: fiberLengthScale,
            fiberOpacity: fiberOpacity,
            unevenStyle: unevenStyle,
            unevenStrength: unevenStrength,
            unevenFreq: unevenFreq,
            unevenAngle: unevenAngle,
            scratchCount: scratchCount,
            scratchIntensity: scratchIntensity,
            scratchHorizontal: scratchHorizontal
        )
    }
}
