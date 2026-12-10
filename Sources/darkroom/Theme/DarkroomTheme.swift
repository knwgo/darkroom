import SwiftUI

enum DarkroomTheme {
    static let obsidianBg = Color(red: 0.051, green: 0.047, blue: 0.043)       // #0D0C0B
    static let panelBg = Color(red: 0.082, green: 0.078, blue: 0.071)          // #151412
    static let cardBg = Color(red: 0.118, green: 0.110, blue: 0.098)           // #1E1C19
    static let elevatedBg = Color(red: 0.149, green: 0.137, blue: 0.122)       // #26231F

    static let safelightAmber = Color(red: 0.847, green: 0.549, blue: 0.227)   // #D88C3A
    static let safelightCrimson = Color(red: 0.761, green: 0.263, blue: 0.212) // #C24336
    static let pickEmerald = Color(red: 0.322, green: 0.620, blue: 0.420)      // #529E6B

    static let paperIvory = Color(red: 0.929, green: 0.906, blue: 0.863)       // #EDE7DC
    static let warmStone = Color(red: 0.557, green: 0.529, blue: 0.490)        // #8E877D
    static let hairline = Color.white.opacity(0.08)

    static func filmAccentColor(for presetID: String?) -> Color {
        switch presetID {
        case "portra400":
            return Color(red: 0.88, green: 0.65, blue: 0.34) // Warm Portra amber
        case "superia400":
            return Color(red: 0.30, green: 0.70, blue: 0.52) // Fuji emerald
        case "cinestill800t":
            return Color(red: 0.25, green: 0.66, blue: 0.78) // Tungsten teal
        case "gold200":
            return Color(red: 0.92, green: 0.74, blue: 0.24) // Sunlit gold
        case "ilfordHP5":
            return Color(red: 0.74, green: 0.74, blue: 0.72) // Silver gelatin
        default:
            return safelightAmber
        }
    }

    static func brandAccentColor(for brand: String) -> Color {
        switch brand.lowercased() {
        case "kodak":
            return Color(red: 0.92, green: 0.70, blue: 0.24)
        case "fuji":
            return Color(red: 0.28, green: 0.70, blue: 0.50)
        case "ilford":
            return Color(red: 0.76, green: 0.76, blue: 0.74)
        case "agfa":
            return Color(red: 0.82, green: 0.30, blue: 0.26)
        case "polaroid":
            return Color(red: 0.30, green: 0.68, blue: 0.80)
        case "rollei":
            return Color(red: 0.56, green: 0.62, blue: 0.70)
        case "lomography":
            return Color(red: 0.68, green: 0.44, blue: 0.82)
        default:
            return safelightAmber
        }
    }
}

// MARK: - Precision Darkroom Slider

struct DarkroomSlider: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let defaultValue: Float
    let format: String
    var multiplier: Float = 1.0
    var displayOffset: Float = 0.0
    var accentColor: Color = DarkroomTheme.safelightAmber
    var negativeAccentColor: Color? = nil
    var onEditingChanged: ((Bool) -> Void)? = nil

    @State private var isDragging = false

    private var isBipolar: Bool {
        range.lowerBound < 0 && range.upperBound > 0
    }

    private var bipolarMagnitude: Double {
        let maxAbs = max(abs(range.lowerBound), abs(range.upperBound), 0.001)
        return min(1.0, abs(Double(value)) / Double(maxAbs))
    }

    private var activeAccentColor: Color {
        if let neg = negativeAccentColor, value < 0 {
            return neg
        }
        return accentColor
    }

    private var scaledActiveColor: Color {
        guard negativeAccentColor != nil else { return accentColor }
        return activeAccentColor.opacity(0.38 + 0.62 * bipolarMagnitude)
    }

    private var normalizedValue: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(max(0, min(1, (value - range.lowerBound) / span)))
    }

    private var normalizedZero: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return CGFloat(max(0, min(1, (0 - range.lowerBound) / span)))
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(isDragging ? DarkroomTheme.paperIvory : DarkroomTheme.warmStone)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }

                Spacer()

                Text(String(format: format, value * multiplier + displayOffset))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(abs(value - defaultValue) > 0.001 ? activeAccentColor : DarkroomTheme.warmStone)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let thumbX = normalizedValue * w

                ZStack(alignment: .leading) {
                    // Base 2px track
                    if let neg = negativeAccentColor, isBipolar {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [neg.opacity(0.32), Color.white.opacity(0.14), accentColor.opacity(0.32)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 2)
                    } else {
                        Capsule()
                            .fill(Color.white.opacity(0.12))
                            .frame(height: 2)
                    }

                    // Active fill
                    if isBipolar {
                        let zeroX = normalizedZero * w
                        let fillStart = min(zeroX, thumbX)
                        let fillWidth = abs(thumbX - zeroX)
                        if negativeAccentColor != nil {
                            let isNeg = value < 0
                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: isNeg
                                            ? [scaledActiveColor, Color.white.opacity(0.28)]
                                            : [Color.white.opacity(0.28), scaledActiveColor],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: fillWidth, height: 3)
                                .offset(x: fillStart)
                        } else {
                            Rectangle()
                                .fill(accentColor)
                                .frame(width: fillWidth, height: 2)
                                .offset(x: fillStart)
                        }

                        // Center tick
                        Rectangle()
                            .fill(Color.white.opacity(0.35))
                            .frame(width: 1, height: 6)
                            .offset(x: zeroX - 0.5)
                    } else {
                        Capsule()
                            .fill(accentColor)
                            .frame(width: thumbX, height: 2)
                    }

                    // Precision thumb
                    Circle()
                        .fill(isDragging ? activeAccentColor : DarkroomTheme.paperIvory)
                        .frame(width: 10, height: 10)
                        .shadow(color: .black.opacity(0.6), radius: 2, y: 1)
                        .offset(x: max(0, min(w - 10, thumbX - 5)))
                }
                .frame(height: 16)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            if !isDragging {
                                isDragging = true
                                onEditingChanged?(true)
                            }
                            let frac = Float(max(0, min(1, drag.location.x / w)))
                            value = range.lowerBound + frac * (range.upperBound - range.lowerBound)
                        }
                        .onEnded { _ in
                            isDragging = false
                            onEditingChanged?(false)
                        }
                )
            }
            .frame(height: 16)
        }
    }
}

// MARK: - 35mm Film Sprocket Perforations

struct FilmSprocketStrip: View {
    var holeWidth: CGFloat = 10
    var holeHeight: CGFloat = 6
    var spacing: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            let step = holeWidth + spacing
            let count = max(1, Int(geo.size.width / step) + 1)
            HStack(spacing: spacing) {
                ForEach(0..<count, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(DarkroomTheme.obsidianBg)
                        .frame(width: holeWidth, height: holeHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: 1.5)
                                .stroke(Color.white.opacity(0.06), lineWidth: 0.5)
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: holeHeight + 4)
    }
}
