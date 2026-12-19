import Foundation
import simd

public struct BlindDevelopRecipe: Sendable {
    public let editionNumber: Int
    public let seed: UInt32
    public let developedAt: Date

    // 1. Multi-Emitter Physical Light Leak Engine (independent)
    public let lightLeak: LightLeakRecipe
    public let leakIntensity: Float   // 0 = none, else primary emitter intensity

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

    // 5. Film Scratches & Micro-Scratches (independent)
    public let scratchCount: Int      // 0 = none, else 1...3
    public let scratchIntensity: Float // 0.34...0.84 (peak snag pressure; intermittent average is much lower)
    public let scratchHorizontal: Bool
    public let isCinemaGateScratch: Bool

    // 6. ECN-2 Cinema Film Edge Remjet Carbon Residue (rare, cinemaNegative only)
    public let remjetStrength: Float  // 0 = none, else 0.22...0.48 (ultra-restrained outer-edge carbon slurry)
    public let remjetEdge: Int        // 0=left, 1=right, 2=top, 3=bottom
    public let remjetSpan: Float      // 0.22...0.52 localized fraction along the chosen edge

    public init(
        editionNumber: Int,
        seed: UInt32,
        developedAt: Date = Date(),
        lightLeak: LightLeakRecipe = .none,
        leakIntensity: Float = 0,
        dustCount: Int = 0,
        dustScale: Float = 1,
        dustOpacity: Float = 0,
        dustBrightRatio: Float = 0.5,
        fiberCount: Int = 0,
        fiberLengthScale: Float = 1,
        fiberOpacity: Float = 0,
        unevenStyle: Int = 0,
        unevenStrength: Float = 0,
        unevenFreq: Float = 2,
        unevenAngle: Float = 0,
        scratchCount: Int = 0,
        scratchIntensity: Float = 0,
        scratchHorizontal: Bool = false,
        isCinemaGateScratch: Bool = false,
        remjetStrength: Float = 0,
        remjetEdge: Int = 2,
        remjetSpan: Float = 0.32
    ) {
        self.editionNumber = editionNumber
        self.seed = seed
        self.developedAt = developedAt
        self.lightLeak = lightLeak
        self.leakIntensity = leakIntensity
        self.dustCount = dustCount
        self.dustScale = dustScale
        self.dustOpacity = dustOpacity
        self.dustBrightRatio = dustBrightRatio
        self.fiberCount = fiberCount
        self.fiberLengthScale = fiberLengthScale
        self.fiberOpacity = fiberOpacity
        self.unevenStyle = unevenStyle
        self.unevenStrength = unevenStrength
        self.unevenFreq = unevenFreq
        self.unevenAngle = unevenAngle
        self.scratchCount = scratchCount
        self.scratchIntensity = scratchIntensity
        self.scratchHorizontal = scratchHorizontal
        self.isCinemaGateScratch = isCinemaGateScratch
        self.remjetStrength = remjetStrength
        self.remjetEdge = remjetEdge
        self.remjetSpan = remjetSpan
    }

    public var isCleanBath: Bool {
        !lightLeak.isActive &&
        dustCount == 0 &&
        fiberCount == 0 &&
        unevenStrength <= 0.001 &&
        scratchCount == 0 &&
        remjetStrength <= 0.001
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

        if let leakStr = lightLeak.summaryLabel(isChinese: isChinese) {
            parts.append(leakStr)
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
            if isCinemaGateScratch {
                parts.append(isChinese ? "电影片门过片划痕" : "cinema gate scratch")
            } else {
                parts.append(isChinese ? "物理微划痕" : "physical micro-scratch")
            }
        }

        if remjetStrength > 0.001 {
            parts.append(isChinese ? "边缘碳粉残迹" : "edge remjet residue")
        }

        return parts.joined(separator: " · ")
    }

    public var formattedDevelopedAt: String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        return fmt.string(from: developedAt)
    }

    public var exifNotes: String {
        if isCleanBath {
            return "Clean Bath"
        }

        var items: [String] = []

        if let leakLabel = lightLeak.exifLabel {
            items.append(leakLabel)
        }

        if dustCount > 0 {
            items.append("Dust (\(dustCount))")
        }

        if fiberCount > 0 {
            items.append("Micro Fiber (\(fiberCount))")
        }

        if unevenStrength > 0.001 {
            switch unevenStyle {
            case 1: items.append("Uneven Bath (Directional)")
            case 2: items.append("Uneven Bath (Off-Center)")
            default: items.append("Uneven Bath (Mottled)")
            }
        }

        if scratchCount > 0 {
            items.append(isCinemaGateScratch ? "Cinema Gate Scratch (\(scratchCount))" : "Transport Scratch (\(scratchCount))")
        }

        if remjetStrength > 0.001 {
            items.append("Edge Remjet Residue")
        }

        return items.joined(separator: ", ")
    }

    public func exifStamp(filmStockName: String? = nil) -> String {
        var fields: [String] = [
            "DARKROOM LAB",
            "Edition \(formattedEdition)",
            formattedDevelopedAt
        ]
        if let stock = filmStockName, !stock.isEmpty {
            fields.append("Stock: \(stock)")
        }
        fields.append("Print: \(exifNotes)")
        fields.append("Seed \(formattedSeed)")
        return fields.joined(separator: " | ")
    }

    public var exifStamp: String {
        exifStamp(filmStockName: nil)
    }

    public static func leakOnly(
        editionNumber: Int,
        seed: UInt32,
        lightLeak: LightLeakRecipe
    ) -> BlindDevelopRecipe {
        BlindDevelopRecipe(
            editionNumber: editionNumber,
            seed: seed,
            developedAt: Date(),
            lightLeak: lightLeak,
            leakIntensity: lightLeak.peakIntensity,
            dustCount: 0, dustScale: 1, dustOpacity: 0, dustBrightRatio: 0.5,
            fiberCount: 0, fiberLengthScale: 1, fiberOpacity: 0,
            unevenStyle: 0, unevenStrength: 0, unevenFreq: 2, unevenAngle: 0,
            scratchCount: 0, scratchIntensity: 0, scratchHorizontal: false
        )
    }

    // MARK: - Orthogonal Deterministic Generator (SplitMix64)

    public static func generate(
        editionNumber: Int,
        seed: UInt32 = UInt32.random(in: 1...UInt32.max),
        developedAt: Date = Date(),
        roll: LightLeakRollContext? = nil,
        process: FilmProcess = .colorNegative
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

        // 1. Physical Camera Light Leak Engine (orthogonal, p = 0.38; roll-correlated when roll context provided)
        let lightLeak = LightLeakEngine.generate(seed: seed, probability: 0.38, roll: roll)
        let leakIntensity: Float = lightLeak.peakIntensity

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

        // 5. Physical Transport & Handling Micro-Scratches (orthogonal, p = 0.18; slightly higher 0.22 gate bias on ECN-2)
        let isCinema = (process == .cinemaNegative)
        let hasScratch = nextFloat() < (isCinema ? 0.22 : 0.18)
        let scratchCount = hasScratch ? (1 + Int(pow(nextFloat(), 1.5) * 2.4)) : 0
        let scratchIntensity = hasScratch ? nextFloat(isCinema ? 0.30 : 0.36, isCinema ? 0.72 : 0.82) : 0
        let scratchHorizontal = nextFloat() < (isCinema ? 0.88 : 0.72)

        // 6. ECN-2 Cinema Edge Remjet Carbon Residue (rare, ultra-restrained: p = 0.14 on cinemaNegative only)
        let hasRemjet = isCinema && (nextFloat() < 0.14)
        let remjetStrength: Float = hasRemjet ? nextFloat(0.24, 0.48) : 0
        // Prefer long sprocket-adjacent edges (top/bottom = 2/3, 75%) vs short edges (left/right = 0/1, 25%)
        let edgeRoll = nextFloat()
        let remjetEdge: Int = (edgeRoll < 0.38) ? 2 : ((edgeRoll < 0.75) ? 3 : ((edgeRoll < 0.88) ? 0 : 1))
        let remjetSpan: Float = hasRemjet ? nextFloat(0.24, 0.50) : 0.32

        return BlindDevelopRecipe(
            editionNumber: editionNumber,
            seed: seed,
            developedAt: developedAt,
            lightLeak: lightLeak,
            leakIntensity: leakIntensity,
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
            scratchHorizontal: scratchHorizontal,
            isCinemaGateScratch: isCinema && hasScratch,
            remjetStrength: remjetStrength,
            remjetEdge: remjetEdge,
            remjetSpan: remjetSpan
        )
    }
}
