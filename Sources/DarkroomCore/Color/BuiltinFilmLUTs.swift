import Foundation
import simd

public struct FilmPreset: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let defaultInputSpace: LUTInputSpace
    public let lut: LUT3D
}

public enum BuiltinFilmLUTs {
    public static let allPresets: [FilmPreset] = [
        FilmPreset(
            id: "portra400",
            name: "Kodak Portra 400",
            subtitle: "Warm skin tones & soft highlights",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Kodak Portra 400", transform: portra400Transform)
        ),
        FilmPreset(
            id: "superia400",
            name: "Fuji Superia 400",
            subtitle: "Cool emerald shadows & crisp mids",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Fuji Superia 400", transform: superia400Transform)
        ),
        FilmPreset(
            id: "cinestill800t",
            name: "CineStill 800T",
            subtitle: "Tungsten teal shadows & amber highlights",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "CineStill 800T", transform: cinestill800TTransform)
        ),
        FilmPreset(
            id: "gold200",
            name: "Kodak Gold 200",
            subtitle: "Sunlit warmth & nostalgic reds",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Kodak Gold 200", transform: gold200Transform)
        ),
        FilmPreset(
            id: "ilfordHP5",
            name: "Ilford HP5 Plus 400",
            subtitle: "Classic panchromatic silver B&W",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Ilford HP5 Plus 400", transform: ilfordHP5Transform)
        )
    ]

    public static let darkroomStandardPresets: [FilmPreset] = [
        FilmPreset(
            id: "darkroomNeutral100",
            name: "Darkroom Neutral 100",
            subtitle: "Neutral color negative with smooth highlight roll-off",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Darkroom Neutral 100", size: 48) { rgb in
                neutralFilmTransform(
                    rgb,
                    toe: 0.014,
                    shoulder: 0.14,
                    contrast: 1.08,
                    densityStrength: 0.24,
                    baseSat: 0.98,
                    hiDesat: 0.34,
                    shDesat: 0.22,
                    neonKnee: 0.16
                )
            }
        ),
        FilmPreset(
            id: "darkroomPrint200",
            name: "Darkroom Print 200",
            subtitle: "Soft matte print tone with gentle contrast & airy shadows",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Darkroom Print 200", size: 48) { rgb in
                neutralFilmTransform(
                    rgb,
                    toe: 0.032,
                    shoulder: 0.20,
                    contrast: 0.95,
                    densityStrength: 0.16,
                    baseSat: 0.92,
                    hiDesat: 0.42,
                    shDesat: 0.32,
                    neonKnee: 0.22
                )
            }
        ),
        FilmPreset(
            id: "darkroomSlide50",
            name: "Darkroom Slide 50",
            subtitle: "Neutral positive slide with deep shadows & rich color density",
            defaultInputSpace: .sRGB,
            lut: buildLUT(title: "Darkroom Slide 50", size: 48) { rgb in
                neutralFilmTransform(
                    rgb,
                    toe: 0.004,
                    shoulder: 0.10,
                    contrast: 1.20,
                    densityStrength: 0.38,
                    baseSat: 1.07,
                    hiDesat: 0.26,
                    shDesat: 0.18,
                    neonKnee: 0.12
                )
            }
        )
    ]

    public static func preset(for id: String?) -> FilmPreset? {
        guard let id else { return nil }
        return allPresets.first { $0.id == id }
            ?? darkroomStandardPresets.first { $0.id == id }
    }

    // MARK: - 33^3 Builder

    private static func buildLUT(
        title: String,
        size: Int = 33,
        transform: (SIMD3<Float>) -> SIMD3<Float>
    ) -> LUT3D {
        var data = [SIMD4<Float>]()
        data.reserveCapacity(size * size * size)
        let denom = Float(size - 1)
        for b in 0..<size {
            let fb = Float(b) / denom
            for g in 0..<size {
                let fg = Float(g) / denom
                for r in 0..<size {
                    let fr = Float(r) / denom
                    let out = simd_clamp(transform(SIMD3<Float>(fr, fg, fb)), SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
                    data.append(SIMD4<Float>(out.x, out.y, out.z, 1.0))
                }
            }
        }
        return LUT3D(title: title, size: size, data: data)
    }

    // MARK: - Film Color Science Transforms

    private static func filmicCurve(_ x: Float, toe: Float, shoulder: Float, contrast: Float) -> Float {
        // Soft S-curve with lifted toe and gentle highlight roll-off
        let centered = (x - 0.5) * contrast + 0.5
        let s: Float = 1.0 / (1.0 + exp(-(centered - 0.5) * 4.5))
        let s0: Float = 1.0 / (1.0 + exp(Float(0.5 * 4.5)))
        let s1: Float = 1.0 / (1.0 + exp(Float(-0.5 * 4.5)))
        let normS = (s - s0) / (s1 - s0)
        let blended = x * 0.45 + normS * 0.55
        // Lift toe, compress shoulder
        let lifted = toe + blended * (1.0 - toe - shoulder * 0.25)
        return max(0, min(1, lifted))
    }

    private static func adjustSaturation(_ rgb: SIMD3<Float>, amount: Float) -> SIMD3<Float> {
        let luma = 0.2126 * rgb.x + 0.7152 * rgb.y + 0.0722 * rgb.z
        return SIMD3<Float>(repeating: luma) + (rgb - SIMD3<Float>(repeating: luma)) * amount
    }

    private static func portra400Transform(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        // Warm golden-peach highlights, lifted soft shadows with subtle cyan-green
        let c = SIMD3<Float>(
            filmicCurve(rgb.x, toe: 0.025, shoulder: 0.08, contrast: 1.06),
            filmicCurve(rgb.y, toe: 0.028, shoulder: 0.09, contrast: 1.04),
            filmicCurve(rgb.z, toe: 0.032, shoulder: 0.14, contrast: 1.02)
        )
        // Subtle 3x3 film dye crosstalk
        let r = 0.96 * c.x + 0.05 * c.y - 0.01 * c.z
        let g = 0.02 * c.x + 0.95 * c.y + 0.03 * c.z
        let b = -0.02 * c.x + 0.06 * c.y + 0.93 * c.z
        var out = SIMD3<Float>(r, g, b)
        let luma = 0.2126 * out.x + 0.7152 * out.y + 0.0722 * out.z
        // Warm highlight roll
        out += SIMD3<Float>(0.035, 0.015, -0.02) * pow(luma, 1.5)
        // Subtle cyan-green shadow lift
        out += SIMD3<Float>(-0.01, 0.012, 0.014) * pow(1.0 - luma, 2.2)
        return adjustSaturation(out, amount: 0.94)
    }

    private static func superia400Transform(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let c = SIMD3<Float>(
            filmicCurve(rgb.x, toe: 0.015, shoulder: 0.06, contrast: 1.14),
            filmicCurve(rgb.y, toe: 0.024, shoulder: 0.05, contrast: 1.12),
            filmicCurve(rgb.z, toe: 0.022, shoulder: 0.07, contrast: 1.12)
        )
        let r = 0.97 * c.x + 0.01 * c.y + 0.02 * c.z
        let g = -0.01 * c.x + 0.99 * c.y + 0.02 * c.z
        let b = 0.02 * c.x + 0.03 * c.y + 0.95 * c.z
        var out = SIMD3<Float>(r, g, b)
        let luma = 0.2126 * out.x + 0.7152 * out.y + 0.0722 * out.z
        // Cool emerald shadow tint
        out += SIMD3<Float>(-0.02, 0.025, 0.012) * pow(1.0 - luma, 2.0)
        // Slightly cool magenta-pink skin/highlight touch
        out += SIMD3<Float>(0.012, -0.008, 0.018) * pow(luma, 1.6)
        return adjustSaturation(out, amount: 1.05)
    }

    private static func cinestill800TTransform(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let c = SIMD3<Float>(
            filmicCurve(rgb.x, toe: 0.018, shoulder: 0.04, contrast: 1.18),
            filmicCurve(rgb.y, toe: 0.022, shoulder: 0.06, contrast: 1.15),
            filmicCurve(rgb.z, toe: 0.030, shoulder: 0.10, contrast: 1.12)
        )
        var out = c
        let luma = 0.2126 * out.x + 0.7152 * out.y + 0.0722 * out.z
        // Tungsten teal-blue shadows
        out += SIMD3<Float>(-0.045, 0.015, 0.055) * pow(1.0 - luma, 1.8)
        // Warm amber-orange highlights
        out += SIMD3<Float>(0.055, 0.018, -0.045) * pow(luma, 1.8)
        return adjustSaturation(out, amount: 1.04)
    }

    private static func gold200Transform(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        let c = SIMD3<Float>(
            filmicCurve(rgb.x, toe: 0.020, shoulder: 0.05, contrast: 1.16),
            filmicCurve(rgb.y, toe: 0.018, shoulder: 0.07, contrast: 1.14),
            filmicCurve(rgb.z, toe: 0.014, shoulder: 0.16, contrast: 1.10)
        )
        let r = 1.02 * c.x + 0.02 * c.y - 0.04 * c.z
        let g = 0.03 * c.x + 0.96 * c.y + 0.01 * c.z
        let b = -0.02 * c.x + 0.04 * c.y + 0.90 * c.z
        var out = SIMD3<Float>(r, g, b)
        let luma = 0.2126 * out.x + 0.7152 * out.y + 0.0722 * out.z
        // Sunlit warm golden cast
        out += SIMD3<Float>(0.04, 0.022, -0.035) * (0.4 + 0.6 * luma)
        return adjustSaturation(out, amount: 1.10)
    }

    private static func ilfordHP5Transform(_ rgb: SIMD3<Float>) -> SIMD3<Float> {
        // Panchromatic luminance with slight red-filter skin smoothness
        let mono = 0.34 * rgb.x + 0.56 * rgb.y + 0.10 * rgb.z
        let curved = filmicCurve(mono, toe: 0.022, shoulder: 0.05, contrast: 1.22)
        // Very subtle warm silver-gelatin paper tone
        return SIMD3<Float>(curved * 1.005, curved, curved * 0.985)
    }

    private static func neutralFilmTransform(
        _ rgb: SIMD3<Float>,
        toe: Float,
        shoulder: Float,
        contrast: Float,
        densityStrength: Float,
        baseSat: Float,
        hiDesat: Float,
        shDesat: Float,
        neonKnee: Float
    ) -> SIMD3<Float> {
        // Identical per-channel filmic H&D curve preserves strict R=G=B neutrality
        var c = SIMD3<Float>(
            filmicCurve(rgb.x, toe: toe, shoulder: shoulder, contrast: contrast),
            filmicCurve(rgb.y, toe: toe, shoulder: shoulder, contrast: contrast),
            filmicCurve(rgb.z, toe: toe, shoulder: shoulder, contrast: contrast)
        )

        let luma = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
        let maxC = max(c.x, max(c.y, c.z))
        let minC = min(c.x, min(c.y, c.z))
        let chroma = maxC - minC

        // Subtractive dye density: saturated colors gain weight rather than glowing neon
        let densityDrop = chroma * luma * (1.0 - luma) * densityStrength
        c *= max(0.0, 1.0 - densityDrop)

        // Organic highlight & shadow saturation roll-off + gentle neon chroma knee
        let hiFade = hiDesat * pow(max(0.0, (luma - 0.52) / 0.48), 1.6)
        let shFade = shDesat * pow(max(0.0, (0.28 - luma) / 0.28), 1.8)
        let neonCompression = neonKnee * max(0.0, chroma - 0.45) / 0.55
        let satScale = baseSat * (1.0 - hiFade) * (1.0 - shFade) * (1.0 - neonCompression)

        return adjustSaturation(c, amount: satScale)
    }
}
