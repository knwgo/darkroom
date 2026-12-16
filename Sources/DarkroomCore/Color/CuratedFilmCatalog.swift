import Foundation
import simd

public enum FilmProcess: String, Codable, Hashable, Sendable {
    case colorNegative
    case bwNegative
    case slide
    case instant

    /// Numeric process code passed to Metal shaders (0 = no film stock / Original RAW).
    public var shaderCode: Float {
        switch self {
        case .colorNegative: return 1.0
        case .bwNegative: return 2.0
        case .slide: return 3.0
        case .instant: return 4.0
        }
    }
}

public struct CuratedFilmStock: Identifiable, Hashable, Sendable {
    public let id: String
    public let code: String
    public let name: String
    public let brand: String
    public let category: HaldCLUTCategory
    public let process: FilmProcess
    /// Middle-gray (18%) pre-LUT exposure calibration in EV (at 100% LUT strength),
    /// normalizing extreme HaldCLUT exposure jumps while preserving each stock's tonal character
    /// and keeping diffuse paper white (1.0) anchored.
    public let exposureBiasEV: Float
    public let subtitleZh: String
    public let subtitleEn: String
    public let haldRelativePath: String
    public let fallbackBuiltinID: String

    public init(
        id: String,
        code: String,
        name: String,
        brand: String,
        category: HaldCLUTCategory,
        process: FilmProcess,
        exposureBiasEV: Float = 0.0,
        subtitleZh: String,
        subtitleEn: String,
        haldRelativePath: String,
        fallbackBuiltinID: String
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.brand = brand
        self.category = category
        self.process = process
        self.exposureBiasEV = exposureBiasEV
        self.subtitleZh = subtitleZh
        self.subtitleEn = subtitleEn
        self.haldRelativePath = haldRelativePath
        self.fallbackBuiltinID = fallbackBuiltinID
    }
}

public final class CuratedFilmCatalog: @unchecked Sendable {
    public static let allStocks: [CuratedFilmStock] = [
        // MARK: - Darkroom (3)
        CuratedFilmStock(
            id: "darkroomNeutral100",
            code: "DR100",
            name: "Darkroom Neutral 100",
            brand: "Darkroom",
            category: .color,
            process: .colorNegative,
            subtitleZh: "严格中性标准负片，柔和高光滚降与自然色彩厚度",
            subtitleEn: "Neutral color negative with smooth highlight roll-off",
            haldRelativePath: "",
            fallbackBuiltinID: "darkroomNeutral100"
        ),
        CuratedFilmStock(
            id: "darkroomPrint200",
            code: "DR200",
            name: "Darkroom Print 200",
            brand: "Darkroom",
            category: .color,
            process: .colorNegative,
            subtitleZh: "温润暗房相纸质感，柔和反差与空气感暗部",
            subtitleEn: "Soft matte print tone with gentle contrast & airy shadows",
            haldRelativePath: "",
            fallbackBuiltinID: "darkroomPrint200"
        ),
        CuratedFilmStock(
            id: "darkroomSlide50",
            code: "DR50",
            name: "Darkroom Slide 50",
            brand: "Darkroom",
            category: .color,
            process: .slide,
            subtitleZh: "中性通透反转片，扎实暗部与深邃减色法色彩密度",
            subtitleEn: "Neutral positive slide with deep shadows & rich color density",
            haldRelativePath: "",
            fallbackBuiltinID: "darkroomSlide50"
        ),

        // MARK: - Kodak (14)
        CuratedFilmStock(
            id: "portra400",
            code: "P400",
            name: "Kodak Portra 400",
            brand: "Kodak",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.44,
            subtitleZh: "经典人像暖调，柔和宽容高光",
            subtitleEn: "Warm skin tones & wide latitude",
            haldRelativePath: "Color/Kodak/Kodak Portra 400 2.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "portra160",
            code: "P160",
            name: "Kodak Portra 160",
            brand: "Kodak",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.38,
            subtitleZh: "细腻清淡肤色，低反差柔美过渡",
            subtitleEn: "Fine-grain pastel portrait tones",
            haldRelativePath: "Color/Kodak/Kodak Portra 160 2.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "portra800",
            code: "P800",
            name: "Kodak Portra 800",
            brand: "Kodak",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.24,
            subtitleZh: "浓郁暗光暖调，饱满人像质感",
            subtitleEn: "Rich low-light warmth & saturated skin",
            haldRelativePath: "Color/Kodak/Kodak Portra 800 2.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "portra400NC",
            code: "P400NC",
            name: "Kodak Portra 400 NC",
            brand: "Kodak",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.46,
            subtitleZh: "自然中性人像卷，清淡低反差",
            subtitleEn: "Natural neutral color & gentle skin",
            haldRelativePath: "Color/Kodak/Kodak Portra 400 NC 2.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "portra400VC",
            code: "P400VC",
            name: "Kodak Portra 400 VC",
            brand: "Kodak",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.46,
            subtitleZh: "鲜艳人像负片，浓郁暖黄与反差",
            subtitleEn: "Vivid portrait punch & warm contrast",
            haldRelativePath: "Color/Kodak/Kodak Portra 400 VC 2.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "ektar100",
            code: "EK100",
            name: "Kodak Ektar 100",
            brand: "Kodak",
            category: .color,
            process: .colorNegative,
            subtitleZh: "高饱和风光负片，明快红黄色彩",
            subtitleEn: "Vivid landscape saturation & punch",
            haldRelativePath: "Color/Kodak/Kodak Ektar 100.png",
            fallbackBuiltinID: "gold200"
        ),
        CuratedFilmStock(
            id: "ektachrome100",
            code: "E100",
            name: "Kodak Ektachrome 100",
            brand: "Kodak",
            category: .color,
            process: .slide,
            exposureBiasEV: 0.14,
            subtitleZh: "清冷通透正片，干净蓝天与高反差",
            subtitleEn: "Cool, crisp daylight transparency",
            haldRelativePath: "Color/Kodak/Kodak Ektachrome 100 VS.png",
            fallbackBuiltinID: "cinestill800t"
        ),
        CuratedFilmStock(
            id: "elitechrome200",
            code: "EC200",
            name: "Kodak Elite Chrome 200",
            brand: "Kodak",
            category: .color,
            process: .slide,
            subtitleZh: "复古旅行正片，明快暖调与扎实阴影",
            subtitleEn: "Vintage travel slide & rich warmth",
            haldRelativePath: "Color/Kodak/Kodak Elite Chrome 200.png",
            fallbackBuiltinID: "gold200"
        ),
        CuratedFilmStock(
            id: "kodachrome64",
            code: "K64",
            name: "Kodak Kodachrome 64",
            brand: "Kodak",
            category: .color,
            process: .slide,
            exposureBiasEV: -0.12,
            subtitleZh: "复古纪实正片，沉稳深红与暖金",
            subtitleEn: "Iconic archival slide warmth",
            haldRelativePath: "Color/Kodak/Kodak Kodachrome 64.png",
            fallbackBuiltinID: "gold200"
        ),
        CuratedFilmStock(
            id: "kodachrome25",
            code: "K25",
            name: "Kodak Kodachrome 25",
            brand: "Kodak",
            category: .color,
            process: .slide,
            exposureBiasEV: -0.32,
            subtitleZh: "传奇极低感正片，醇厚油画般色彩",
            subtitleEn: "Legendary archival slide richness",
            haldRelativePath: "Color/Kodak/Kodak Kodachrome 25.png",
            fallbackBuiltinID: "gold200"
        ),
        CuratedFilmStock(
            id: "trix400",
            code: "TX400",
            name: "Kodak Tri-X 400",
            brand: "Kodak",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -0.28,
            subtitleZh: "硬朗纪实黑白，深沉黑位与高反差",
            subtitleEn: "Gritty, high-contrast photojournalism",
            haldRelativePath: "Black-and-White/Kodak/Kodak TRI-X 400 2.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "tmax400",
            code: "TM400",
            name: "Kodak T-Max 400",
            brand: "Kodak",
            category: .blackAndWhite,
            process: .bwNegative,
            subtitleZh: "现代平板颗粒黑白，锐利中灰阶",
            subtitleEn: "Fine T-grain clarity & tonal range",
            haldRelativePath: "Black-and-White/Kodak/Kodak T-Max 400.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "tmax100",
            code: "TM100",
            name: "Kodak T-Max 100",
            brand: "Kodak",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: 0.16,
            subtitleZh: "极细颗粒黑白，清澈细腻灰阶",
            subtitleEn: "Ultra-fine T-grain & crisp tones",
            haldRelativePath: "Black-and-White/Kodak/Kodak T-Max 100.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "tmax3200",
            code: "TM3200",
            name: "Kodak T-Max 3200",
            brand: "Kodak",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -0.26,
            subtitleZh: "高感暗夜黑白，粗犷街拍质感",
            subtitleEn: "High-speed gritty night monochrome",
            haldRelativePath: "Black-and-White/Kodak/Kodak TMAX 3200 2.png",
            fallbackBuiltinID: "ilfordHP5"
        ),

        // MARK: - Fuji (15)
        CuratedFilmStock(
            id: "pro400h",
            code: "400H",
            name: "Fuji Pro 400H",
            brand: "Fuji",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.36,
            subtitleZh: "清新日系青绿暗部，通透空气感",
            subtitleEn: "Airy pastel greens & cool shadows",
            haldRelativePath: "Color/Fuji/Fuji 400H 2.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "fuji160c",
            code: "160C",
            name: "Fuji Pro 160C",
            brand: "Fuji",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.36,
            subtitleZh: "通透人像负片，柔和高光与干净肤色",
            subtitleEn: "Clean portrait negative & crisp greens",
            haldRelativePath: "Color/Fuji/Fuji 160C 2.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "fuji800z",
            code: "800Z",
            name: "Fuji Pro 800Z",
            brand: "Fuji",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.36,
            subtitleZh: "暗光人像绝唱，柔润暖白与青绿暗部",
            subtitleEn: "Low-light portrait warmth & cool shadows",
            haldRelativePath: "Color/Fuji/Fuji 800Z 2.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "superiaReala100",
            code: "REALA",
            name: "Fuji Superia Reala 100",
            brand: "Fuji",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.08,
            subtitleZh: "四感色层经典卷，真实细腻自然色调",
            subtitleEn: "True-to-life color & subtle greens",
            haldRelativePath: "Color/Fuji/Fuji Superia Reala 100.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "superia400",
            code: "S400",
            name: "Fuji Superia 400",
            brand: "Fuji",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.38,
            subtitleZh: "街头日常负片，翠绿阴影与明快反差",
            subtitleEn: "Crisp street look & emerald shadows",
            haldRelativePath: "Color/Fuji/Fuji Superia 400 2.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "superia1600",
            code: "S1600",
            name: "Fuji Superia 1600",
            brand: "Fuji",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: -0.24,
            subtitleZh: "高感夜景负片，浓郁绿青暗部氛围",
            subtitleEn: "High-speed night film atmosphere",
            haldRelativePath: "Color/Fuji/Fuji Superia 1600 2.png",
            fallbackBuiltinID: "cinestill800t"
        ),
        CuratedFilmStock(
            id: "velvia50",
            code: "V50",
            name: "Fuji Velvia 50",
            brand: "Fuji",
            category: .color,
            process: .slide,
            exposureBiasEV: 0.14,
            subtitleZh: "极致浓郁反转片，深邃蓝绿与晚霞",
            subtitleEn: "Rich slide contrast for landscapes",
            haldRelativePath: "Color/Fuji/Fuji Velvia 50.png",
            fallbackBuiltinID: "cinestill800t"
        ),
        CuratedFilmStock(
            id: "provia100f",
            code: "PR100",
            name: "Fuji Provia 100F",
            brand: "Fuji",
            category: .color,
            process: .slide,
            exposureBiasEV: 0.08,
            subtitleZh: "中性准确反转片，清澈自然色彩",
            subtitleEn: "Neutral, crisp daylight slide",
            haldRelativePath: "Color/Fuji/Fuji Provia 100F.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "provia400x",
            code: "PR400X",
            name: "Fuji Provia 400X",
            brand: "Fuji",
            category: .color,
            process: .slide,
            subtitleZh: "高速专业正片，明快反差与通透蓝色",
            subtitleEn: "High-speed crisp slide & vivid blues",
            haldRelativePath: "Color/Fuji/Fuji Provia 400X.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "astia100f",
            code: "AS100",
            name: "Fuji Astia 100F",
            brand: "Fuji",
            category: .color,
            process: .slide,
            subtitleZh: "柔和人像正片，温润肤色与平滑过渡",
            subtitleEn: "Soft portrait slide & smooth skin",
            haldRelativePath: "Color/Fuji/Fuji Astia 100F.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "sensia100",
            code: "SEN100",
            name: "Fuji Sensia 100",
            brand: "Fuji",
            category: .color,
            process: .slide,
            exposureBiasEV: -0.16,
            subtitleZh: "清淡日常正片，自然温柔色彩",
            subtitleEn: "Natural everyday daylight slide",
            haldRelativePath: "Color/Fuji/Fuji Sensia 100.png",
            fallbackBuiltinID: "superia400"
        ),
        CuratedFilmStock(
            id: "fp100c",
            code: "FP100",
            name: "Fuji FP-100c",
            brand: "Fuji",
            category: .color,
            process: .instant,
            exposureBiasEV: -0.54,
            subtitleZh: "经典彩色撕拉片，怀旧浓郁氛围",
            subtitleEn: "Iconic instant peel-apart film look",
            haldRelativePath: "Color/Fuji/Fuji FP-100c 3.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "acros100",
            code: "ACROS",
            name: "Fuji Neopan Acros 100",
            brand: "Fuji",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: 0.28,
            subtitleZh: "极细银盐黑白，丝滑高光与建筑质感",
            subtitleEn: "Ultra-fine grain & smooth highlights",
            haldRelativePath: "Black-and-White/Fuji/Fuji Neopan Acros 100.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "neopan1600",
            code: "N1600",
            name: "Fuji Neopan 1600",
            brand: "Fuji",
            category: .blackAndWhite,
            process: .bwNegative,
            subtitleZh: "高感抓拍黑白，强烈明暗反差",
            subtitleEn: "High-speed street monochrome punch",
            haldRelativePath: "Black-and-White/Fuji/Fuji Neopan 1600 2.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "fp3000b",
            code: "FP3000",
            name: "Fuji FP-3000b",
            brand: "Fuji",
            category: .blackAndWhite,
            process: .instant,
            exposureBiasEV: -0.28,
            subtitleZh: "高速黑白撕拉片，硬朗街头质感",
            subtitleEn: "High-speed B&W instant peel-apart",
            haldRelativePath: "Black-and-White/Fuji/Fuji FP-3000b 3.png",
            fallbackBuiltinID: "ilfordHP5"
        ),

        // MARK: - Ilford (6)
        CuratedFilmStock(
            id: "ilfordHP5",
            code: "HP5",
            name: "Ilford HP5 Plus 400",
            brand: "Ilford",
            category: .blackAndWhite,
            process: .bwNegative,
            subtitleZh: "经典全色黑白，宽广灰阶层次",
            subtitleEn: "Classic panchromatic B&W latitude",
            haldRelativePath: "Black-and-White/Ilford/Ilford HP5 Plus 400.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "ilfordFP4",
            code: "FP4",
            name: "Ilford FP4 Plus 125",
            brand: "Ilford",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -0.30,
            subtitleZh: "中速细腻黑白，丰富细节与影调",
            subtitleEn: "Medium-speed crisp B&W detail",
            haldRelativePath: "Black-and-White/Ilford/Ilford FP4 Plus 125.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "ilfordDelta400",
            code: "D400",
            name: "Ilford Delta 400",
            brand: "Ilford",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: 0.15,
            subtitleZh: "现代高解析黑白，通透中间调",
            subtitleEn: "Modern high-acutance monochrome",
            haldRelativePath: "Black-and-White/Ilford/Ilford Delta 400.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "ilfordDelta100",
            code: "D100",
            name: "Ilford Delta 100",
            brand: "Ilford",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -0.34,
            subtitleZh: "极细颗粒黑白，静物风光建筑首选",
            subtitleEn: "Fine-grain high-resolution monochrome",
            haldRelativePath: "Black-and-White/Ilford/Ilford Delta 100.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "ilfordDelta3200",
            code: "D3200",
            name: "Ilford Delta 3200",
            brand: "Ilford",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -0.05,
            subtitleZh: "暗夜高感黑白，浓烈氛围与粗颗粒",
            subtitleEn: "Low-light atmospheric B&W grain",
            haldRelativePath: "Black-and-White/Ilford/Ilford Delta 3200 2.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "ilfordPanF50",
            code: "PANF",
            name: "Ilford Pan F Plus 50",
            brand: "Ilford",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -0.30,
            subtitleZh: "ISO 50 极细黑白，丝滑高反差影调",
            subtitleEn: "ISO 50 ultra-fine grain & rich contrast",
            haldRelativePath: "Black-and-White/Ilford/Ilford Pan F Plus 50.png",
            fallbackBuiltinID: "ilfordHP5"
        ),

        // MARK: - Agfa (4)
        CuratedFilmStock(
            id: "agfavista200",
            code: "AV200",
            name: "Agfa Vista 200",
            brand: "Agfa",
            category: .color,
            process: .colorNegative,
            subtitleZh: "浓烈欧系红调，温暖怀旧日常卷",
            subtitleEn: "Punchy reds & nostalgic warmth",
            haldRelativePath: "Color/Agfa/Agfa Vista 200.png",
            fallbackBuiltinID: "gold200"
        ),
        CuratedFilmStock(
            id: "agfaPrecisa100",
            code: "PREC",
            name: "Agfa Precisa 100",
            brand: "Agfa",
            category: .color,
            process: .slide,
            exposureBiasEV: 0.08,
            subtitleZh: "清冽德系正片，干净冷调与高亮",
            subtitleEn: "Crisp cool slide & clean highlights",
            haldRelativePath: "Color/Agfa/Agfa Precisa 100.png",
            fallbackBuiltinID: "cinestill800t"
        ),
        CuratedFilmStock(
            id: "agfaUltra100",
            code: "ULTRA",
            name: "Agfa Ultra Color 100",
            brand: "Agfa",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: 0.28,
            subtitleZh: "极高饱和负片，浓艳红黄撞色",
            subtitleEn: "Ultra-vivid color saturation & punch",
            haldRelativePath: "Color/Agfa/Agfa Ultra Color 100.png",
            fallbackBuiltinID: "gold200"
        ),
        CuratedFilmStock(
            id: "agfaAPX100",
            code: "APX",
            name: "Agfa APX 100",
            brand: "Agfa",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: -1.18,
            subtitleZh: "德系经典黑白，扎实暗部密度",
            subtitleEn: "Classic German silver B&W depth",
            haldRelativePath: "Black-and-White/Agfa/Agfa APX 100.png",
            fallbackBuiltinID: "ilfordHP5"
        ),

        // MARK: - Polaroid (3)
        CuratedFilmStock(
            id: "polaroid690",
            code: "P690",
            name: "Polaroid 690 Warm",
            brand: "Polaroid",
            category: .color,
            process: .instant,
            exposureBiasEV: -0.36,
            subtitleZh: "经典撕拉片暖调，独特青褐阴影",
            subtitleEn: "Instant peel-apart warmth & teal shadows",
            haldRelativePath: "Color/Polaroid/Polaroid 690 Warm 3.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "polaroid669",
            code: "P669",
            name: "Polaroid 669",
            brand: "Polaroid",
            category: .color,
            process: .instant,
            exposureBiasEV: -0.14,
            subtitleZh: "经典宝丽来一次成像，柔和奶油色调",
            subtitleEn: "Classic instant film soft pastel palette",
            haldRelativePath: "Color/Polaroid/Polaroid 669 3.png",
            fallbackBuiltinID: "portra400"
        ),
        CuratedFilmStock(
            id: "polaroidPX680",
            code: "PX680",
            name: "Polaroid PX-680",
            brand: "Polaroid",
            category: .color,
            process: .instant,
            exposureBiasEV: -0.54,
            subtitleZh: "经典 600 相纸风味，复古偏青暗部",
            subtitleEn: "Vintage instant 600 teal-tinted shadows",
            haldRelativePath: "Color/Polaroid/Polaroid PX-680 3.png",
            fallbackBuiltinID: "portra400"
        ),

        // MARK: - Rollei (2)
        CuratedFilmStock(
            id: "rolleiRetro80s",
            code: "R80S",
            name: "Rollei Retro 80s",
            brand: "Rollei",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: 0.20,
            subtitleZh: "德系高反差黑白，深邃通透暗调",
            subtitleEn: "Deep contrast & extended red sensitivity",
            haldRelativePath: "Black-and-White/Rollei/Rollei Retro 80s.png",
            fallbackBuiltinID: "ilfordHP5"
        ),
        CuratedFilmStock(
            id: "rolleiIR400",
            code: "RIR",
            name: "Rollei IR 400",
            brand: "Rollei",
            category: .blackAndWhite,
            process: .bwNegative,
            exposureBiasEV: 0.38,
            subtitleZh: "近红外黑白感，深黑天空与通透植被",
            subtitleEn: "Infrared-inspired dark skies & bright foliage",
            haldRelativePath: "Black-and-White/Rollei/Rollei IR 400.png",
            fallbackBuiltinID: "ilfordHP5"
        ),

        // MARK: - Lomography (2)
        CuratedFilmStock(
            id: "lomoXPro200",
            code: "XPRO",
            name: "Lomography X-Pro 200",
            brand: "Lomography",
            category: .color,
            process: .colorNegative,
            subtitleZh: "正片负冲戏剧色彩，青绿阴影与明黄高光",
            subtitleEn: "Cross-processed teal shadows & bold contrast",
            haldRelativePath: "Color/Lomography/Lomography X-Pro Slide 200.png",
            fallbackBuiltinID: "cinestill800t"
        ),
        CuratedFilmStock(
            id: "lomoRedscale100",
            code: "RED",
            name: "Lomography Redscale 100",
            brand: "Lomography",
            category: .color,
            process: .colorNegative,
            exposureBiasEV: 0.48,
            subtitleZh: "反装红调胶片，炽热琥珀与落日红橙",
            subtitleEn: "Reverse-wound fiery amber & crimson look",
            haldRelativePath: "Color/Lomography/Lomography Redscale 100.png",
            fallbackBuiltinID: "gold200"
        )
    ]

    public static func stock(for id: String?) -> CuratedFilmStock? {
        guard let id else { return nil }
        return allStocks.first { $0.id == id }
    }

    private let lock = NSLock()
    private var cache: [String: LUT3D] = [:]

    public init() {}

    private static let resourceBundle: Bundle? = {
        let bundleName = "darkroom_DarkroomCore.bundle"
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(bundleName),
            Bundle.main.bundleURL.appendingPathComponent(bundleName),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(bundleName)
        ]
        for case let url? in candidates {
            if let b = Bundle(url: url) {
                return b
            }
        }
        return Bundle.module
    }()

    public func loadLUT(for stockID: String?) -> LUT3D? {
        guard let stock = Self.stock(for: stockID) else { return nil }

        lock.lock()
        if let cached = cache[stock.id] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        var loaded: LUT3D?
        if let url = Self.resourceBundle?.url(forResource: stock.id, withExtension: "dlut", subdirectory: "FilmLUTs") {
            loaded = try? LUTParser.parseBinaryLUT(url: url, title: stock.name)
        }

        if loaded == nil {
            loaded = BuiltinFilmLUTs.preset(for: stock.fallbackBuiltinID)?.lut
        }

        // Enforce pure monochrome neutrality for all Black-and-White stocks
        if let lut = loaded, stock.category == .blackAndWhite {
            let monoData = lut.data.map { v -> SIMD4<Float> in
                let y = 0.2126 * v.x + 0.7152 * v.y + 0.0722 * v.z
                return SIMD4<Float>(y, y, y, v.w)
            }
            loaded = LUT3D(
                title: lut.title,
                size: lut.size,
                domainMin: lut.domainMin,
                domainMax: lut.domainMax,
                data: monoData
            )
        }

        if let lut = loaded {
            lock.lock()
            cache[stock.id] = lut
            lock.unlock()
        }
        return loaded
    }
}
