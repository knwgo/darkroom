import SwiftUI

enum DarkroomTheme {
    // Neutral graphite darkroom palette (color-accurate canvas & surfaces)
    static let obsidianBg = Color(red: 0.043, green: 0.043, blue: 0.047)       // #0B0B0C
    static let panelBg = Color(red: 0.075, green: 0.075, blue: 0.082)          // #131315
    static let cardBg = Color(red: 0.094, green: 0.094, blue: 0.106)           // #18181B
    static let elevatedBg = Color(red: 0.137, green: 0.137, blue: 0.153)       // #232327
    static let recessBg = Color(red: 0.055, green: 0.055, blue: 0.063)         // #0E0E10

    static let safelightAmber = Color(red: 0.878, green: 0.588, blue: 0.259)   // #E09642
    static let safelightCrimson = Color(red: 0.820, green: 0.290, blue: 0.255) // #D14A41
    static let pickEmerald = Color(red: 0.263, green: 0.678, blue: 0.420)      // #43AD6B

    static let paperIvory = Color(red: 0.937, green: 0.925, blue: 0.902)       // #EFECE6
    static let warmStone = Color(red: 0.549, green: 0.541, blue: 0.525)        // #8C8A86
    static let hairline = Color.white.opacity(0.06)
    static let subtleBorder = Color.white.opacity(0.07)
    static let hoverFill = Color.white.opacity(0.06)

    static func filmAccentColor(for presetID: String?) -> Color {
        switch presetID {
        case "portra400":
            return Color(red: 0.88, green: 0.65, blue: 0.34)
        case "superia400":
            return Color(red: 0.30, green: 0.70, blue: 0.52)
        case "cinestill800t":
            return Color(red: 0.25, green: 0.66, blue: 0.78)
        case "gold200":
            return Color(red: 0.92, green: 0.74, blue: 0.24)
        case "ilfordHP5":
            return Color(red: 0.74, green: 0.74, blue: 0.72)
        default:
            return safelightAmber
        }
    }

    static func brandAccentColor(for brand: String) -> Color {
        switch brand.lowercased() {
        case "darkroom":
            return Color(red: 0.86, green: 0.46, blue: 0.36)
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

// MARK: - Segmented Control

struct DarkroomSegmentOption<Selection: Hashable>: Identifiable {
    let value: Selection
    let title: String
    var icon: String? = nil

    var id: Selection { value }
}

struct DarkroomSegmentedControl<Selection: Hashable>: View {
    @Binding var selection: Selection
    let options: [DarkroomSegmentOption<Selection>]
    var accentColor: Color = DarkroomTheme.paperIvory
    var activeFill: Color = Color(red: 0.149, green: 0.149, blue: 0.169) // #26262B
    var compact: Bool = false

    @State private var hoveredValue: Selection?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = selection == option.value
                let isHovered = hoveredValue == option.value
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        selection = option.value
                    }
                } label: {
                    HStack(spacing: 4) {
                        if let icon = option.icon {
                            Image(systemName: icon)
                                .font(.system(size: compact ? 10 : 11, weight: isSelected ? .semibold : .medium))
                        }
                        if !option.title.isEmpty {
                            Text(option.title)
                                .font(.system(size: compact ? 10.5 : 11, weight: isSelected ? .semibold : .medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(
                        isSelected
                            ? accentColor
                            : (isHovered ? DarkroomTheme.paperIvory.opacity(0.85) : DarkroomTheme.warmStone)
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, compact ? 7 : 9)
                    .padding(.vertical, compact ? 4 : 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(
                                isSelected
                                    ? activeFill
                                    : (isHovered ? DarkroomTheme.hoverFill : Color.clear)
                            )
                            .shadow(color: isSelected ? .black.opacity(0.35) : .clear, radius: 2, y: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredValue = hovering ? option.value : (hoveredValue == option.value ? nil : hoveredValue)
                }
            }
        }
        .padding(2.5)
        .background(DarkroomTheme.recessBg, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
        )
    }
}

// MARK: - Unified Pill Button

enum DarkroomButtonStyle {
    case ghost
    case subtle
    case prominent
    case destructive
}

struct DarkroomPillButton: View {
    let title: String?
    var icon: String? = nil
    var style: DarkroomButtonStyle = .subtle
    var isActive: Bool = false
    var isDisabled: Bool = false
    var compact: Bool = false
    let action: () -> Void

    @State private var isHovering = false

    init(
        _ title: String? = nil,
        icon: String? = nil,
        style: DarkroomButtonStyle = .subtle,
        isActive: Bool = false,
        isDisabled: Bool = false,
        compact: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.style = style
        self.isActive = isActive
        self.isDisabled = isDisabled
        self.compact = compact
        self.action = action
    }

    private var foregroundColor: Color {
        if isDisabled {
            return DarkroomTheme.warmStone.opacity(0.60)
        }
        switch style {
        case .prominent:
            return DarkroomTheme.obsidianBg
        case .destructive:
            return DarkroomTheme.safelightCrimson
        case .subtle:
            return isActive ? DarkroomTheme.safelightAmber : DarkroomTheme.paperIvory.opacity(0.92)
        case .ghost:
            return isActive
                ? DarkroomTheme.safelightAmber
                : (isHovering ? DarkroomTheme.paperIvory : DarkroomTheme.warmStone)
        }
    }

    private var backgroundColor: Color {
        if isDisabled {
            return style == .prominent ? DarkroomTheme.cardBg.opacity(0.65) : Color.clear
        }
        switch style {
        case .prominent:
            return isHovering
                ? DarkroomTheme.safelightAmber.opacity(0.92)
                : DarkroomTheme.safelightAmber
        case .destructive:
            return isHovering
                ? DarkroomTheme.safelightCrimson.opacity(0.22)
                : DarkroomTheme.safelightCrimson.opacity(0.14)
        case .subtle:
            if isActive {
                return DarkroomTheme.safelightAmber.opacity(isHovering ? 0.22 : 0.16)
            }
            return isHovering ? DarkroomTheme.elevatedBg : DarkroomTheme.cardBg
        case .ghost:
            if isActive {
                return DarkroomTheme.safelightAmber.opacity(0.14)
            }
            return isHovering ? DarkroomTheme.hoverFill : Color.clear
        }
    }

    private var borderColor: Color {
        if isDisabled { return Color.clear }
        switch style {
        case .prominent:
            return Color.clear
        case .destructive:
            return DarkroomTheme.safelightCrimson.opacity(0.32)
        case .subtle:
            return isActive ? DarkroomTheme.safelightAmber.opacity(0.45) : DarkroomTheme.subtleBorder
        case .ghost:
            return Color.clear
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon = icon {
                    Image(systemName: icon)
                        .font(.system(size: compact ? 10.5 : 11.5, weight: style == .prominent ? .semibold : .medium))
                }
                if let title = title, !title.isEmpty {
                    Text(title)
                        .font(.system(size: compact ? 11 : 11.5, weight: style == .prominent ? .semibold : .medium))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, title == nil ? (compact ? 6 : 7) : (compact ? 9 : 11))
            .padding(.vertical, compact ? 5 : 6)
            .background(backgroundColor, in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(borderColor, lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .fixedSize()
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}

// MARK: - Section Card

struct DarkroomSectionCard<Content: View>: View {
    let title: String?
    var trailing: AnyView? = nil
    @ViewBuilder let content: () -> Content

    init(
        title: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.trailing = nil
        self.content = content
    }

    init<Trailing: View>(
        title: String,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.trailing = AnyView(trailing())
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let title = title {
                HStack(spacing: 6) {
                    Circle()
                        .fill(DarkroomTheme.safelightAmber.opacity(0.85))
                        .frame(width: 4, height: 4)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.92))
                    Spacer()
                    if let trailing = trailing {
                        trailing
                    }
                }
            }

            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DarkroomTheme.cardBg, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
        )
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
    @State private var isHovering = false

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
        return activeAccentColor.opacity(0.45 + 0.55 * bipolarMagnitude)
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

    private var isModified: Bool {
        abs(value - defaultValue) > 0.001
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isDragging || isHovering ? DarkroomTheme.paperIvory : DarkroomTheme.warmStone)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }

                Spacer()

                Text(String(format: format, value * multiplier + displayOffset))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(isModified ? activeAccentColor : DarkroomTheme.warmStone)
                    .onTapGesture(count: 2) {
                        value = defaultValue
                    }
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let thumbX = normalizedValue * w
                let thumbSize: CGFloat = (isDragging || isHovering) ? 13 : 11.5

                ZStack(alignment: .leading) {
                    // Base 4px recessed track
                    if let neg = negativeAccentColor, isBipolar {
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [neg.opacity(0.28), Color.white.opacity(0.10), accentColor.opacity(0.28)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(height: 4)
                    } else {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 4)
                    }

                    // Active fill
                    if isBipolar {
                        let zeroX = normalizedZero * w
                        let fillStart = min(zeroX, thumbX)
                        let fillWidth = abs(thumbX - zeroX)
                        if negativeAccentColor != nil {
                            let isNeg = value < 0
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: isNeg
                                            ? [scaledActiveColor, Color.white.opacity(0.25)]
                                            : [Color.white.opacity(0.25), scaledActiveColor],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: fillWidth, height: 4)
                                .offset(x: fillStart)
                        } else {
                            Capsule()
                                .fill(accentColor.opacity(0.85))
                                .frame(width: fillWidth, height: 4)
                                .offset(x: fillStart)
                        }

                        // Center tick
                        RoundedRectangle(cornerRadius: 0.5)
                            .fill(Color.white.opacity(0.32))
                            .frame(width: 1, height: 7)
                            .offset(x: zeroX - 0.5)
                    } else {
                        Capsule()
                            .fill(accentColor.opacity(0.88))
                            .frame(width: thumbX, height: 4)
                    }

                    // Precision thumb
                    Circle()
                        .fill(isDragging ? activeAccentColor : DarkroomTheme.paperIvory)
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Circle()
                                .stroke(DarkroomTheme.obsidianBg.opacity(0.85), lineWidth: 1.5)
                        )
                        .shadow(
                            color: isDragging ? activeAccentColor.opacity(0.4) : .black.opacity(0.55),
                            radius: isDragging ? 4 : 2.5,
                            y: 1
                        )
                        .offset(x: max(0, min(w - thumbSize, thumbX - thumbSize / 2)))
                }
                .frame(height: 18)
                .contentShape(Rectangle())
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        isHovering = hovering
                    }
                }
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
            .frame(height: 18)
        }
    }
}

// MARK: - Split Toning Hue Slider

struct DarkroomHueSlider: View {
    let title: String
    @Binding var hue: Float

    @State private var isDragging = false
    @State private var isHovering = false

    private var currentColor: Color {
        Color(hue: Double(hue), saturation: 0.85, brightness: 0.92)
    }

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(isDragging || isHovering ? DarkroomTheme.paperIvory : DarkroomTheme.warmStone)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(currentColor)
                        .frame(width: 8, height: 8)
                    Text("\(Int((hue * 360).rounded()))°")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(DarkroomTheme.warmStone)
                }
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let thumbSize: CGFloat = (isDragging || isHovering) ? 13 : 11.5
                let thumbX = CGFloat(max(0, min(1, hue))) * w

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: (0...6).map { i in
                                    Color(hue: Double(i) / 6.0, saturation: 0.80, brightness: 0.88)
                                },
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .opacity(0.75)
                        .frame(height: 4)

                    Circle()
                        .fill(currentColor)
                        .frame(width: thumbSize, height: thumbSize)
                        .overlay(
                            Circle()
                                .stroke(DarkroomTheme.paperIvory, lineWidth: 1.5)
                        )
                        .shadow(color: .black.opacity(0.6), radius: 2.5, y: 1)
                        .offset(x: max(0, min(w - thumbSize, thumbX - thumbSize / 2)))
                }
                .frame(height: 18)
                .contentShape(Rectangle())
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.12)) {
                        isHovering = hovering
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            isDragging = true
                            hue = Float(max(0, min(1, drag.location.x / w)))
                        }
                        .onEnded { _ in
                            isDragging = false
                        }
                )
            }
            .frame(height: 18)
        }
    }
}

// MARK: - Compact Mini Slider & Menu Chip

struct DarkroomMiniSlider: View {
    @Binding var value: CGFloat
    let range: ClosedRange<CGFloat>
    var accentColor: Color = DarkroomTheme.safelightAmber

    @State private var isDragging = false
    @State private var isHovering = false

    private var normalizedValue: CGFloat {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return max(0, min(1, (value - range.lowerBound) / span))
    }

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let thumbX = normalizedValue * w
            let thumbSize: CGFloat = (isDragging || isHovering) ? 12 : 10.5

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.white.opacity(0.10))
                    .frame(height: 3)

                Capsule()
                    .fill(isDragging || isHovering ? accentColor : DarkroomTheme.warmStone.opacity(0.85))
                    .frame(width: thumbX, height: 3)

                Circle()
                    .fill(DarkroomTheme.paperIvory)
                    .frame(width: thumbSize, height: thumbSize)
                    .overlay(
                        Circle()
                            .stroke(DarkroomTheme.obsidianBg.opacity(0.85), lineWidth: 1.5)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                    .offset(x: max(0, min(w - thumbSize, thumbX - thumbSize / 2)))
            }
            .frame(height: 18)
            .contentShape(Rectangle())
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    isHovering = hovering
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        isDragging = true
                        let frac = max(0, min(1, drag.location.x / w))
                        value = range.lowerBound + frac * (range.upperBound - range.lowerBound)
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
        .frame(height: 18)
    }
}

struct DarkroomMenuLabel: View {
    let title: String
    var icon: String? = nil
    var isActive: Bool = false

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 5) {
            if let icon = icon {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(isActive ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
            }
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.9))
                .lineLimit(1)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(DarkroomTheme.warmStone.opacity(0.8))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            isHovering ? DarkroomTheme.elevatedBg : DarkroomTheme.recessBg,
            in: RoundedRectangle(cornerRadius: 7)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(Color.white.opacity(isHovering ? 0.10 : 0.06), lineWidth: 0.75)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}

// MARK: - 35mm Film Sprocket Perforations

struct FilmSprocketStrip: View {
    var holeWidth: CGFloat = 9
    var holeHeight: CGFloat = 5
    var spacing: CGFloat = 11

    var body: some View {
        GeometryReader { geo in
            let step = holeWidth + spacing
            let count = max(1, Int(geo.size.width / step) + 1)
            HStack(spacing: spacing) {
                ForEach(0..<count, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(DarkroomTheme.obsidianBg.opacity(0.85))
                        .frame(width: holeWidth, height: holeHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: 1.5)
                                .stroke(Color.white.opacity(0.04), lineWidth: 0.5)
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: holeHeight + 4)
    }
}
