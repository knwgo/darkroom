import SwiftUI
import DarkroomCore

enum DarkroomStage: Int, CaseIterable, Identifiable {
    case emulsion
    case develop
    case tone
    case easel

    var id: Int { rawValue }

    var icon: String {
        switch self {
        case .emulsion: return "film"
        case .develop: return "dial.medium"
        case .tone: return "point.topleft.down.curvedto.point.bottomright.up"
        case .easel: return "crop.rotate"
        }
    }

    @MainActor
    func title(settings: AppSettings) -> String {
        switch self {
        case .emulsion: return settings.t(.stageEmulsion)
        case .develop: return settings.t(.stageDevelop)
        case .tone: return settings.t(.stageTone)
        case .easel: return settings.t(.stageEasel)
        }
    }
}

struct InspectorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @State private var activeStage: DarkroomStage = .emulsion
    @State private var showAspectRatioPopover = false

    var body: some View {
        VStack(spacing: 0) {
            // Pinned Real-Time Histogram
            HistogramView(data: viewModel.histogram)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            // 4-Stage Analog Lab Bench Tab Bar (clean recessed pill bar)
            HStack(spacing: 3) {
                ForEach(DarkroomStage.allCases) { stage in
                    let selected = activeStage == stage
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            activeStage = stage
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: stage.icon)
                                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                            Text(stage.title(settings: settings))
                                .font(.system(size: 10, weight: selected ? .semibold : .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(selected ? Color(red: 0.141, green: 0.141, blue: 0.161) : Color.clear)
                                .shadow(color: selected ? .black.opacity(0.35) : .clear, radius: 2, y: 1)
                        )
                        .foregroundStyle(selected ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
                        .contentShape(RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(DarkroomTheme.recessBg, in: RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
            )
            .padding(.horizontal, 12)
            .padding(.bottom, 10)

            Rectangle()
                .fill(DarkroomTheme.hairline)
                .frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch activeStage {
                    case .emulsion:
                        emulsionStage
                    case .develop:
                        developStage
                    case .tone:
                        toneStage
                    case .easel:
                        easelStage
                    }
                }
                .padding(12)
            }
        }
        .frame(width: 308)
        .background(DarkroomTheme.panelBg)
    }

    // MARK: - Stage 1: Emulsion, Halation & Silver Grain

    private var filteredStocks: [CuratedFilmStock] {
        CuratedFilmCatalog.allStocks.filter { stock in
            switch viewModel.filmShelfFilter {
            case .all: return true
            case .favorites: return settings.favoriteStockIDs.contains(stock.id)
            case .color: return stock.category == .color
            case .bw: return stock.category == .blackAndWhite
            }
        }
    }

    private var groupedStocks: [(brand: String, stocks: [CuratedFilmStock])] {
        let brandOrder = ["Darkroom", "Kodak", "Fuji", "Ilford", "Agfa", "Polaroid", "Rollei", "Lomography"]
        return brandOrder.compactMap { brand in
            let matching = filteredStocks.filter { $0.brand == brand }
            return matching.isEmpty ? nil : (brand, matching)
        }
    }

    private var emulsionStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            DarkroomSectionCard(title: settings.t(.filmStock)) {
                DarkroomSegmentedControl(
                    selection: $viewModel.filmShelfFilter,
                    options: [
                        DarkroomSegmentOption(value: FilmShelfFilter.all, title: settings.t(.haldCategoryAll)),
                        DarkroomSegmentOption(value: FilmShelfFilter.favorites, title: "★ \(settings.t(.favoritesFilter))"),
                        DarkroomSegmentOption(value: FilmShelfFilter.color, title: settings.t(.haldCategoryColor)),
                        DarkroomSegmentOption(value: FilmShelfFilter.bw, title: settings.t(.haldCategoryBW))
                    ],
                    accentColor: DarkroomTheme.safelightAmber,
                    compact: true
                )

                // Natural RAW (No Emulsion)
                FilmBoxCard(
                    code: "RAW",
                    title: settings.t(.naturalRAW),
                    accent: DarkroomTheme.warmStone,
                    isMonochrome: false,
                    isSelected: viewModel.params.filmLUT.selectedPresetID == nil,
                    isFavorite: nil,
                    onSelect: { viewModel.selectStock(nil) },
                    onToggleFavorite: nil
                )

                // Brand-Grouped Film Stock List
                ScrollViewReader { scrollProxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(groupedStocks, id: \.brand) { group in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(DarkroomTheme.brandAccentColor(for: group.brand))
                                            .frame(width: 4.5, height: 4.5)
                                        Text(group.brand.uppercased())
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                            .tracking(1.1)
                                            .foregroundStyle(DarkroomTheme.warmStone.opacity(0.85))
                                        if group.brand == "Darkroom" {
                                            Text(settings.t(.darkroomBuiltInBadge))
                                                .font(.system(size: 8.5, weight: .semibold))
                                                .foregroundStyle(DarkroomTheme.brandAccentColor(for: group.brand))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1.5)
                                                .background(
                                                    DarkroomTheme.brandAccentColor(for: group.brand).opacity(0.14),
                                                    in: Capsule()
                                                )
                                        }
                                    }
                                    .padding(.top, 2)
                                    .padding(.leading, 2)

                                    ForEach(group.stocks) { stock in
                                        let isBW = stock.category == .blackAndWhite
                                        let cardAccent = isBW ? Color(white: 0.78) : DarkroomTheme.brandAccentColor(for: stock.brand)
                                        FilmBoxCard(
                                            code: stock.code,
                                            title: stock.name,
                                            accent: cardAccent,
                                            isMonochrome: isBW,
                                            tag: stockTag(for: stock),
                                            isSelected: viewModel.params.filmLUT.selectedPresetID == stock.id,
                                            isFavorite: settings.favoriteStockIDs.contains(stock.id),
                                            onSelect: { viewModel.selectStock(stock) },
                                            onToggleFavorite: { settings.toggleFavorite(stock.id) }
                                        )
                                        .id(stock.id)
                                    }

                                    if group.brand == "Darkroom" {
                                        Rectangle()
                                            .fill(DarkroomTheme.hairline)
                                            .frame(height: 1)
                                            .padding(.top, 4)
                                    }
                                }
                            }
                        }
                    }
                    .frame(height: 244)
                    .onChange(of: viewModel.params.filmLUT.selectedPresetID) { _, newID in
                        if let id = newID {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                scrollProxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }

                let selectedStock = CuratedFilmCatalog.stock(for: viewModel.params.filmLUT.selectedPresetID)
                if viewModel.activeLUT != nil && selectedStock?.category != .blackAndWhite {
                    DarkroomSlider(
                        title: settings.t(.developerStrength),
                        value: $viewModel.params.filmLUT.intensity,
                        range: 0...1,
                        defaultValue: 0.75,
                        format: "%.0f%%",
                        multiplier: 100
                    )
                }
            }

            DarkroomSectionCard(title: settings.t(.filmAtmosphere)) {
                DarkroomSlider(
                    title: settings.t(.halationAmount),
                    value: $viewModel.params.halation.intensity,
                    range: 0...1,
                    defaultValue: 0,
                    format: "%.0f%%",
                    multiplier: 100
                )
                if viewModel.params.halation.intensity > 0.001 {
                    let isBW = CuratedFilmCatalog.stock(for: viewModel.params.filmLUT.selectedPresetID)?.category == .blackAndWhite
                    VStack(alignment: .leading, spacing: 10) {
                        if !isBW {
                            DarkroomSegmentedControl(
                                selection: $viewModel.params.halation.mode,
                                options: [
                                    DarkroomSegmentOption(value: HalationMode.halation, title: settings.t(.halationModeClassic)),
                                    DarkroomSegmentOption(value: HalationMode.bloom, title: settings.t(.halationModeBloom))
                                ],
                                accentColor: DarkroomTheme.safelightAmber,
                                compact: true
                            )
                        }
                        DarkroomSlider(
                            title: settings.t(.halationThreshold),
                            value: $viewModel.params.halation.threshold,
                            range: 0.5...0.98,
                            defaultValue: 0.80,
                            format: "%.0f%%",
                            multiplier: 100
                        )
                        DarkroomSlider(
                            title: settings.t(.halationRadius),
                            value: $viewModel.params.halation.radius,
                            range: 0.5...3.0,
                            defaultValue: 1.5,
                            format: "%.2fx"
                        )
                    }
                    .padding(10)
                    .background(DarkroomTheme.recessBg.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
                    )
                }

                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(height: 1)
                    .padding(.vertical, 2)

                DarkroomSlider(
                    title: settings.t(.blackMist),
                    value: $viewModel.params.mist,
                    range: 0...1,
                    defaultValue: 0,
                    format: "%.0f%%",
                    multiplier: 100
                )
                DarkroomSlider(
                    title: settings.t(.filmFade),
                    value: $viewModel.params.fade,
                    range: 0...1,
                    defaultValue: 0,
                    format: "%.0f%%",
                    multiplier: 100
                )
            }

            DarkroomSectionCard(title: settings.t(.silverGrain)) {
                Menu {
                    ForEach(GrainProfile.allCases) { p in
                        Button {
                            viewModel.selectGrainProfile(p)
                        } label: {
                            if viewModel.params.grain.profile == p {
                                Label(grainProfileLabel(p), systemImage: "checkmark")
                            } else {
                                Text(grainProfileLabel(p))
                            }
                        }
                    }
                } label: {
                    DarkroomMenuLabel(
                        title: grainProfileLabel(viewModel.params.grain.profile),
                        isActive: viewModel.params.grain.profile != .none
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            } content: {
                if viewModel.params.grain.profile != .none {
                    DarkroomSlider(
                        title: settings.t(.grainAmount),
                        value: $viewModel.params.grain.intensity,
                        range: 0...1,
                        defaultValue: viewModel.params.grain.profile.defaultSettings.intensity,
                        format: "%.0f%%",
                        multiplier: 100
                    )
                    DarkroomSlider(
                        title: settings.t(.grainSize),
                        value: $viewModel.params.grain.size,
                        range: 0.5...3.0,
                        defaultValue: viewModel.params.grain.profile.defaultSettings.size,
                        format: "%.2fx"
                    )
                    DarkroomSlider(
                        title: settings.t(.grainRoughness),
                        value: $viewModel.params.grain.roughness,
                        range: 0...1,
                        defaultValue: viewModel.params.grain.profile.defaultSettings.roughness,
                        format: "%.0f%%",
                        multiplier: 100
                    )
                    let isBWStock = CuratedFilmCatalog.stock(for: viewModel.params.filmLUT.selectedPresetID)?.category == .blackAndWhite
                    if !isBWStock && viewModel.params.grain.profile != .silverMono {
                        DarkroomSlider(
                            title: settings.t(.grainChroma),
                            value: $viewModel.params.grain.chromaAmount,
                            range: 0...1,
                            defaultValue: viewModel.params.grain.profile.defaultSettings.chromaAmount,
                            format: "%.0f%%",
                            multiplier: 100
                        )
                    }
                } else {
                    Text(grainProfileLabel(.none))
                        .font(.system(size: 11))
                        .foregroundStyle(DarkroomTheme.warmStone.opacity(0.75))
                }
            }
        }
    }

    // MARK: - Stage 2: Develop (Linear Light)

    private var developStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            DarkroomSectionCard(title: settings.t(.stageDevelop)) {
                DarkroomSlider(title: settings.t(.exposure), value: $viewModel.params.exposure, range: -4...4, defaultValue: 0, format: "%+.2f EV")
                DarkroomSlider(title: settings.t(.contrast), value: $viewModel.params.contrast, range: -1...1, defaultValue: 0, format: "%+.2f")
                DarkroomSlider(title: settings.t(.highlights), value: $viewModel.params.highlights, range: -1...1, defaultValue: 0, format: "%+.2f")
                DarkroomSlider(title: settings.t(.shadows), value: $viewModel.params.shadows, range: -1...1, defaultValue: 0, format: "%+.2f")
            }

            DarkroomSectionCard(title: settings.t(.colorBalanceSection)) {
                DarkroomSegmentedControl(
                    selection: $viewModel.params.colorBalanceMode,
                    options: [
                        DarkroomSegmentOption(value: ColorBalanceMode.cmy, title: settings.t(.colorBalanceModeCMY)),
                        DarkroomSegmentOption(value: ColorBalanceMode.tempTint, title: settings.t(.colorBalanceModeTempTint))
                    ],
                    accentColor: DarkroomTheme.safelightAmber,
                    compact: true
                )

                if viewModel.params.colorBalanceMode == .cmy {
                    DarkroomSlider(
                        title: settings.t(.filterC),
                        value: $viewModel.params.filterC,
                        range: -1...1,
                        defaultValue: 0,
                        format: "%+.0f CC",
                        multiplier: 100,
                        accentColor: Color(red: 0.25, green: 0.78, blue: 0.88),
                        negativeAccentColor: Color(red: 0.92, green: 0.34, blue: 0.32)
                    )
                    DarkroomSlider(
                        title: settings.t(.filterM),
                        value: $viewModel.params.filterM,
                        range: -1...1,
                        defaultValue: 0,
                        format: "%+.0f CC",
                        multiplier: 100,
                        accentColor: Color(red: 0.88, green: 0.36, blue: 0.74),
                        negativeAccentColor: Color(red: 0.34, green: 0.82, blue: 0.48)
                    )
                    DarkroomSlider(
                        title: settings.t(.filterY),
                        value: $viewModel.params.filterY,
                        range: -1...1,
                        defaultValue: 0,
                        format: "%+.0f CC",
                        multiplier: 100,
                        accentColor: Color(red: 0.94, green: 0.80, blue: 0.24),
                        negativeAccentColor: Color(red: 0.34, green: 0.56, blue: 0.94)
                    )
                } else {
                    DarkroomSlider(
                        title: settings.t(.temperature),
                        value: $viewModel.params.temperature,
                        range: -1...1,
                        defaultValue: 0,
                        format: "%+.2f",
                        accentColor: Color(red: 0.95, green: 0.74, blue: 0.28),
                        negativeAccentColor: Color(red: 0.38, green: 0.64, blue: 0.96)
                    )
                    DarkroomSlider(
                        title: settings.t(.tint),
                        value: $viewModel.params.tint,
                        range: -1...1,
                        defaultValue: 0,
                        format: "%+.2f",
                        accentColor: Color(red: 0.88, green: 0.36, blue: 0.74),
                        negativeAccentColor: Color(red: 0.34, green: 0.82, blue: 0.48)
                    )
                }

                DarkroomSlider(title: settings.t(.saturation), value: $viewModel.params.saturation, range: -1...1, defaultValue: 0, format: "%+.2f")
            }

            DarkroomSectionCard(title: settings.t(.opticsSection)) {
                DarkroomSlider(title: settings.t(.clarity), value: $viewModel.params.clarity, range: -1...1, defaultValue: 0, format: "%+.0f", multiplier: 100)
                DarkroomSlider(title: settings.t(.sharpness), value: $viewModel.params.sharpness, range: -1...1, defaultValue: 0, format: "%+.0f", multiplier: 100)
                DarkroomSlider(title: settings.t(.vignette), value: $viewModel.params.vignette, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)
            }
        }
    }

    // MARK: - Stage 3: Tone (Curves & Split Toning)

    private var toneStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            DarkroomSectionCard(title: settings.t(.toneCurves)) {
                CurveEditorView(curves: $viewModel.params.curves, settings: settings)
            }

            DarkroomSectionCard(title: settings.t(.splitToning)) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(settings.t(.shadowTint))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.85))
                    DarkroomHueSlider(title: settings.t(.hue), hue: $viewModel.params.splitToning.shadowHue)
                    DarkroomSlider(title: settings.t(.saturation), value: $viewModel.params.splitToning.shadowSaturation, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)

                    Text(settings.t(.highlightTint))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.85))
                        .padding(.top, 4)
                    DarkroomHueSlider(title: settings.t(.hue), hue: $viewModel.params.splitToning.highlightHue)
                    DarkroomSlider(title: settings.t(.saturation), value: $viewModel.params.splitToning.highlightSaturation, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)

                    DarkroomSlider(title: settings.t(.balance), value: $viewModel.params.splitToning.balance, range: -1...1, defaultValue: 0, format: "%+.2f")
                        .padding(.top, 4)
                }
            }
        }
    }

    // MARK: - Stage 4: Easel (Crop & Rotate)

    private var easelStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            DarkroomSectionCard(title: settings.t(.stageEasel)) {
                HStack(spacing: 8) {
                    DarkroomPillButton(
                        settings.t(.rotateCCW),
                        icon: "rotate.left",
                        style: .subtle,
                        compact: true
                    ) {
                        viewModel.rotate90(clockwise: false)
                    }
                    .frame(maxWidth: .infinity)

                    DarkroomPillButton(
                        settings.t(.rotateCW),
                        icon: "rotate.right",
                        style: .subtle,
                        compact: true
                    ) {
                        viewModel.rotate90(clockwise: true)
                    }
                    .frame(maxWidth: .infinity)
                }

                DarkroomSlider(
                    title: settings.t(.straighten),
                    value: $viewModel.params.geometry.straightenDegrees,
                    range: -45...45,
                    defaultValue: 0,
                    format: "%+.1f°",
                    onEditingChanged: { editing in
                        viewModel.isStraightening = editing
                    }
                )

                HStack {
                    Text(settings.t(.filmFormat))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DarkroomTheme.warmStone)
                    Spacer()
                    Button {
                        showAspectRatioPopover.toggle()
                    } label: {
                        DarkroomMenuLabel(
                            title: formatLabel(viewModel.params.geometry.aspectRatio),
                            isActive: viewModel.params.geometry.aspectRatio != .original
                        )
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showAspectRatioPopover, arrowEdge: .bottom) {
                        AspectRatioPopoverView(
                            viewModel: viewModel,
                            settings: settings,
                            formatLabel: formatLabel,
                            onDismiss: { showAspectRatioPopover = false }
                        )
                    }
                }

                HStack(spacing: 8) {
                    DarkroomPillButton(
                        viewModel.isCropping ? settings.t(.doneCrop) : settings.t(.cropFrame),
                        icon: "crop",
                        style: viewModel.isCropping ? .prominent : .subtle,
                        isActive: viewModel.isCropping,
                        compact: true
                    ) {
                        if viewModel.isCropping {
                            viewModel.commitCrop()
                        } else {
                            viewModel.isCropping = true
                        }
                    }
                    .help(viewModel.isCropping ? settings.t(.doneCropHint) : settings.t(.cropFrame))

                    Spacer()

                    DarkroomPillButton(
                        settings.t(.reset),
                        style: .ghost,
                        compact: true
                    ) {
                        var next = viewModel.params
                        next.geometry = GeometrySettings()
                        viewModel.draftCrop = CGRect(x: 0, y: 0, width: 1, height: 1)
                        viewModel.params = next
                    }
                }
            }
        }
    }

    private func stockTag(for stock: CuratedFilmStock) -> String? {
        switch stock.id {
        case "darkroomNeutral100": return settings.t(.stockTagNeutral)
        case "darkroomPrint200": return settings.t(.stockTagPrint)
        case "darkroomSlide50": return settings.t(.stockTagSlide)
        default:
            return stock.process == .cinemaNegative ? "CINE" : nil
        }
    }

    private func grainProfileLabel(_ profile: GrainProfile) -> String {
        switch profile {
        case .none: return settings.t(.grainNone)
        case .fine100: return settings.t(.grainFine100)
        case .medium400: return settings.t(.grainClassic400)
        case .coarse800: return settings.t(.grainCoarse800)
        case .silverMono: return settings.t(.grainMono400)
        }
    }

    private func formatLabel(_ ratio: CropAspectRatio) -> String {
        switch ratio {
        case .original: return settings.t(.aspectOriginal)
        case .free: return settings.t(.aspectFree)
        case .ratio3x2: return settings.t(.aspect3x2)
        case .ratio4x3: return settings.t(.aspect4x3)
        case .ratio1x1: return settings.t(.aspect1x1)
        case .ratio4x5: return settings.t(.aspect4x5)
        case .ratio16x9: return settings.t(.aspect16x9)
        case .custom(let custom): return custom.displayLabel
        }
    }
}

// MARK: - Aspect Ratio Popover (Built-in + Add/Delete Custom Ratios)

private struct AspectRatioPopoverView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings
    let formatLabel: (CropAspectRatio) -> String
    let onDismiss: () -> Void

    @State private var isAddingCustom = false
    @State private var widthText = ""
    @State private var heightText = ""
    @State private var errorMessage: String?
    @State private var isHoveringAddRow = false
    @FocusState private var focusedField: AddField?

    private enum AddField: Hashable {
        case width
        case height
    }

    private let modeRatios: [CropAspectRatio] = [.original, .free]
    private let standardRatios: [CropAspectRatio] = [.ratio3x2, .ratio4x3, .ratio1x1, .ratio16x9, .ratio4x5]

    private var canAttemptSubmit: Bool {
        !widthText.trimmingCharacters(in: .whitespaces).isEmpty
            && !heightText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(modeRatios) { ratio in
                AspectRatioOptionRow(
                    title: formatLabel(ratio),
                    isSelected: viewModel.params.geometry.aspectRatio == ratio,
                    isMonospaced: false,
                    onSelect: {
                        viewModel.applyAspectRatio(ratio)
                        DarkroomFeedback.shared.play(.loupeClick)
                        onDismiss()
                    }
                )
            }

            popoverDivider

            ForEach(standardRatios) { ratio in
                AspectRatioOptionRow(
                    title: formatLabel(ratio),
                    isSelected: viewModel.params.geometry.aspectRatio == ratio,
                    isMonospaced: false,
                    onSelect: {
                        viewModel.applyAspectRatio(ratio)
                        DarkroomFeedback.shared.play(.loupeClick)
                        onDismiss()
                    }
                )
            }

            if !settings.customAspectRatios.isEmpty {
                popoverDivider

                Text(settings.t(.customAspectSection))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(DarkroomTheme.warmStone.opacity(0.75))
                    .padding(.horizontal, 8)
                    .padding(.top, 2)
                    .padding(.bottom, 2)

                if settings.customAspectRatios.count > 6 {
                    ScrollView {
                        customRatiosList
                    }
                    .frame(maxHeight: 168)
                } else {
                    customRatiosList
                }
            }

            popoverDivider

            if isAddingCustom {
                addCustomForm
            } else {
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        isAddingCustom = true
                        errorMessage = nil
                    }
                    DispatchQueue.main.async {
                        focusedField = .width
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(DarkroomTheme.safelightAmber)
                        Text(settings.t(.addCustomAspect))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(isHoveringAddRow ? DarkroomTheme.paperIvory : DarkroomTheme.paperIvory.opacity(0.88))
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        isHoveringAddRow ? DarkroomTheme.hoverFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.10)) {
                        isHoveringAddRow = hovering
                    }
                }
            }
        }
        .padding(8)
        .frame(width: 232)
        .background(DarkroomTheme.panelBg)
        .preferredColorScheme(.dark)
    }

    private var customRatiosList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(settings.customAspectRatios) { custom in
                let ratio = CropAspectRatio.custom(custom)
                AspectRatioOptionRow(
                    title: custom.displayLabel,
                    isSelected: viewModel.params.geometry.aspectRatio == ratio,
                    isMonospaced: true,
                    deleteHelp: settings.t(.deleteCustomAspectHelp),
                    onSelect: {
                        viewModel.applyAspectRatio(ratio)
                        DarkroomFeedback.shared.play(.loupeClick)
                        onDismiss()
                    },
                    onDelete: {
                        withAnimation(.easeOut(duration: 0.15)) {
                            settings.removeCustomAspectRatio(custom)
                        }
                        DarkroomFeedback.shared.play(.loupeClick)
                    }
                )
            }
        }
    }

    private var addCustomForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ratioNumberField(
                    placeholder: settings.t(.aspectWidthPlaceholder),
                    text: $widthText,
                    field: .width
                )
                .onSubmit {
                    if heightText.trimmingCharacters(in: .whitespaces).isEmpty {
                        focusedField = .height
                    } else {
                        submitCustomRatio()
                    }
                }
                .onChange(of: widthText) { _, newValue in
                    errorMessage = nil
                    splitCombinedInputIfNeeded(newValue)
                }

                Text(":")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.warmStone)

                ratioNumberField(
                    placeholder: settings.t(.aspectHeightPlaceholder),
                    text: $heightText,
                    field: .height
                )
                .onSubmit {
                    submitCustomRatio()
                }
                .onChange(of: heightText) { _, _ in
                    errorMessage = nil
                }

                DarkroomPillButton(
                    settings.t(.addAction),
                    style: .prominent,
                    isDisabled: !canAttemptSubmit,
                    compact: true
                ) {
                    submitCustomRatio()
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DarkroomTheme.safelightCrimson)
                    .padding(.horizontal, 2)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 4)
    }

    private func ratioNumberField(placeholder: String, text: Binding<String>, field: AddField) -> some View {
        let isFocused = focusedField == field
        return TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .multilineTextAlignment(.center)
            .foregroundStyle(DarkroomTheme.paperIvory)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity)
            .background(DarkroomTheme.recessBg, in: RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(
                        isFocused ? DarkroomTheme.safelightAmber.opacity(0.55) : DarkroomTheme.subtleBorder,
                        lineWidth: 0.75
                    )
            )
            .focused($focusedField, equals: field)
    }

    private var popoverDivider: some View {
        Rectangle()
            .fill(DarkroomTheme.hairline)
            .frame(height: 1)
            .padding(.vertical, 4)
    }

    private func parsePositiveNumber(_ raw: String) -> Double? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    private func splitCombinedInputIfNeeded(_ input: String) {
        let separators = CharacterSet(charactersIn: ":：/xX×")
        let parts = input.components(separatedBy: separators)
        guard parts.count == 2 else { return }
        let left = parts[0].trimmingCharacters(in: .whitespaces)
        let right = parts[1].trimmingCharacters(in: .whitespaces)
        guard !left.isEmpty else { return }
        widthText = left
        if !right.isEmpty {
            heightText = right
        }
        focusedField = .height
    }

    private func submitCustomRatio() {
        guard let w = parsePositiveNumber(widthText),
              let h = parsePositiveNumber(heightText) else {
            errorMessage = settings.t(.customAspectInvalid)
            return
        }
        switch settings.addCustomAspectRatio(width: w, height: h) {
        case .added(let custom):
            widthText = ""
            heightText = ""
            errorMessage = nil
            isAddingCustom = false
            viewModel.applyAspectRatio(.custom(custom))
            DarkroomFeedback.shared.play(.loupeClick)
            onDismiss()
        case .invalidInput:
            errorMessage = settings.t(.customAspectInvalid)
        case .outOfRange:
            errorMessage = settings.t(.customAspectOutOfRange)
        case .alreadyExists:
            errorMessage = settings.t(.customAspectDuplicate)
        }
    }
}

private struct AspectRatioOptionRow: View {
    let title: String
    let isSelected: Bool
    let isMonospaced: Bool
    var deleteHelp: String = ""
    let onSelect: () -> Void
    var onDelete: (() -> Void)? = nil

    @State private var isRowHovered = false
    @State private var isDeleteHovered = false

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: isMonospaced ? .monospaced : .default))
                        .foregroundStyle(isSelected ? DarkroomTheme.safelightAmber : DarkroomTheme.paperIvory.opacity(0.92))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DarkroomTheme.safelightAmber)
                    }
                }
                .padding(.leading, 8)
                .padding(.trailing, onDelete == nil ? 8 : 4)
                .padding(.vertical, 5.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(
                            isDeleteHovered
                                ? DarkroomTheme.safelightCrimson
                                : DarkroomTheme.warmStone.opacity(isRowHovered ? 0.85 : 0.42)
                        )
                        .frame(width: 20, height: 20)
                        .background(
                            isDeleteHovered ? DarkroomTheme.safelightCrimson.opacity(0.16) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(deleteHelp)
                .padding(.trailing, 4)
                .onHover { hovering in
                    withAnimation(.easeOut(duration: 0.10)) {
                        isDeleteHovered = hovering
                    }
                }
            }
        }
        .background(
            isSelected
                ? DarkroomTheme.safelightAmber.opacity(isRowHovered ? 0.16 : 0.11)
                : (isRowHovered ? DarkroomTheme.hoverFill : Color.clear),
            in: RoundedRectangle(cornerRadius: 6)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isRowHovered = hovering
            }
        }
    }
}

// MARK: - Film Box Card

private struct FilmBoxCard: View {
    let code: String
    let title: String
    let accent: Color
    let isMonochrome: Bool
    var tag: String? = nil
    let isSelected: Bool
    let isFavorite: Bool?
    let onSelect: () -> Void
    let onToggleFavorite: (() -> Void)?

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            // Embedded rounded emulsion color bar
            RoundedRectangle(cornerRadius: 1.5)
                .fill(accent)
                .frame(width: 3, height: 18)

            Button(action: onSelect) {
                HStack(spacing: 8) {
                    Text(code)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? DarkroomTheme.obsidianBg : accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2.5)
                        .frame(minWidth: 40)
                        .background(isSelected ? accent : accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))

                    Text(title)
                        .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? DarkroomTheme.paperIvory : DarkroomTheme.paperIvory.opacity(0.86))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if let tag = tag, !tag.isEmpty {
                        Text(tag)
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 3))
                    } else if isMonochrome {
                        Text("B&W")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.72))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let fav = isFavorite, let toggleFav = onToggleFavorite {
                Button(action: toggleFav) {
                    Image(systemName: fav ? "star.fill" : "star")
                        .font(.system(size: 10))
                        .foregroundStyle(fav ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(isHovering ? 0.7 : 0.35))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 7)
                .fill(
                    isSelected
                        ? accent.opacity(0.12)
                        : (isHovering ? DarkroomTheme.hoverFill : DarkroomTheme.recessBg.opacity(0.6))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7)
                .stroke(isSelected ? accent.opacity(0.55) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}
