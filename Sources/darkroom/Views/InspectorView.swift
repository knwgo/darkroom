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

private enum FilmShelfFilter: String, CaseIterable {
    case all, favorites, color, bw
}

struct InspectorView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @State private var activeStage: DarkroomStage = .emulsion
    @State private var shelfFilter: FilmShelfFilter = .all

    var body: some View {
        VStack(spacing: 0) {
            // Pinned Real-Time Histogram
            HistogramView(data: viewModel.histogram)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)
                .background(DarkroomTheme.panelBg)

            // 4-Stage Analog Lab Bench Tab Bar
            HStack(spacing: 4) {
                ForEach(DarkroomStage.allCases) { stage in
                    let selected = activeStage == stage
                    Button {
                        activeStage = stage
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: stage.icon)
                                .font(.system(size: 13))
                            Text(stage.title(settings: settings))
                                .font(.system(size: 10, weight: selected ? .semibold : .medium))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? DarkroomTheme.cardBg : Color.clear)
                        .foregroundStyle(selected ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(selected ? DarkroomTheme.safelightAmber.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .background(DarkroomTheme.panelBg)

            Divider().overlay(DarkroomTheme.hairline)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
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
                .padding(14)
            }
        }
        .frame(width: 296)
        .background(DarkroomTheme.panelBg)
    }

    // MARK: - Stage 1: Emulsion, Halation & Silver Grain

    private var filteredStocks: [CuratedFilmStock] {
        CuratedFilmCatalog.allStocks.filter { stock in
            switch shelfFilter {
            case .all: return true
            case .favorites: return settings.favoriteStockIDs.contains(stock.id)
            case .color: return stock.category == .color
            case .bw: return stock.category == .blackAndWhite
            }
        }
    }

    private var groupedStocks: [(brand: String, stocks: [CuratedFilmStock])] {
        let brandOrder = ["Kodak", "Fuji", "Ilford", "Agfa", "Polaroid", "Rollei", "Lomography"]
        return brandOrder.compactMap { brand in
            let matching = filteredStocks.filter { $0.brand == brand }
            return matching.isEmpty ? nil : (brand, matching)
        }
    }

    private var emulsionStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(settings.t(.filmStock))

            // Clean Film Shelf Filter
            Picker("", selection: $shelfFilter) {
                Text(settings.t(.haldCategoryAll)).tag(FilmShelfFilter.all)
                Text("★ \(settings.t(.favoritesFilter))").tag(FilmShelfFilter.favorites)
                Text(settings.t(.haldCategoryColor)).tag(FilmShelfFilter.color)
                Text(settings.t(.haldCategoryBW)).tag(FilmShelfFilter.bw)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            // Natural RAW (No Emulsion)
            filmBoxCard(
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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(groupedStocks, id: \.brand) { group in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(DarkroomTheme.brandAccentColor(for: group.brand))
                                    .frame(width: 5, height: 5)
                                Text(group.brand.uppercased())
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .tracking(1.0)
                                    .foregroundStyle(DarkroomTheme.warmStone)
                            }
                            .padding(.top, 2)

                            ForEach(group.stocks) { stock in
                                let isBW = stock.category == .blackAndWhite
                                let cardAccent = isBW ? Color(white: 0.78) : DarkroomTheme.brandAccentColor(for: stock.brand)
                                filmBoxCard(
                                    code: stock.code,
                                    title: stock.name,
                                    accent: cardAccent,
                                    isMonochrome: isBW,
                                    isSelected: viewModel.params.filmLUT.selectedPresetID == stock.id,
                                    isFavorite: settings.favoriteStockIDs.contains(stock.id),
                                    onSelect: { viewModel.selectStock(stock) },
                                    onToggleFavorite: { settings.toggleFavorite(stock.id) }
                                )
                            }
                        }
                    }
                }
            }
            .frame(height: 280)

            if viewModel.activeLUT != nil {
                DarkroomSlider(
                    title: settings.t(.developerStrength),
                    value: $viewModel.params.filmLUT.intensity,
                    range: 0...1,
                    defaultValue: 1.0,
                    format: "%.0f%%",
                    multiplier: 100
                )
            }

            Divider().overlay(DarkroomTheme.hairline)

            // Film Halation
            sectionTitle(settings.t(.halation))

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
                if !isBW {
                    Picker("", selection: $viewModel.params.halation.mode) {
                        Text(settings.t(.halationModeClassic)).tag(HalationMode.halation)
                        Text(settings.t(.halationModeBloom)).tag(HalationMode.bloom)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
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

            Divider().overlay(DarkroomTheme.hairline)

            // Silver Halide Grain
            HStack {
                sectionTitle(settings.t(.silverGrain))
                Spacer()
                Picker("", selection: Binding(
                    get: { viewModel.params.grain.profile },
                    set: { viewModel.selectGrainProfile($0) }
                )) {
                    ForEach(GrainProfile.allCases) { p in
                        Text(grainProfileLabel(p)).tag(p)
                    }
                }
                .labelsHidden()
                .frame(width: 135)
                .controlSize(.small)
            }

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
                DarkroomSlider(
                    title: settings.t(.grainChroma),
                    value: $viewModel.params.grain.chromaAmount,
                    range: 0...1,
                    defaultValue: viewModel.params.grain.profile.defaultSettings.chromaAmount,
                    format: "%.0f%%",
                    multiplier: 100
                )
            }
        }
    }

    private func filmBoxCard(
        code: String,
        title: String,
        accent: Color,
        isMonochrome: Bool,
        isSelected: Bool,
        isFavorite: Bool?,
        onSelect: @escaping () -> Void,
        onToggleFavorite: (() -> Void)?
    ) -> some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(accent)
                .frame(width: 4)

            Button(action: onSelect) {
                HStack(spacing: 8) {
                    Text(code)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? DarkroomTheme.obsidianBg : accent)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .frame(minWidth: 42)
                        .background(isSelected ? accent : accent.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 4))

                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? DarkroomTheme.paperIvory : DarkroomTheme.paperIvory.opacity(0.88))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if isMonochrome {
                        Text("B&W")
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.72))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                }
                .padding(.leading, 8)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let fav = isFavorite, let toggleFav = onToggleFavorite {
                Button(action: toggleFav) {
                    Image(systemName: fav ? "star.fill" : "star")
                        .font(.system(size: 10))
                        .foregroundStyle(fav ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(0.45))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .background(isSelected ? DarkroomTheme.elevatedBg : DarkroomTheme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(isSelected ? accent : DarkroomTheme.hairline, lineWidth: isSelected ? 1.5 : 1)
        )
    }

    // MARK: - Stage 2: Develop (Linear Light)

    private var developStage: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(settings.t(.stageDevelop))

            DarkroomSlider(title: settings.t(.exposure), value: $viewModel.params.exposure, range: -4...4, defaultValue: 0, format: "%+.2f EV")
            DarkroomSlider(title: settings.t(.contrast), value: $viewModel.params.contrast, range: -1...1, defaultValue: 0, format: "%+.2f")
            DarkroomSlider(title: settings.t(.highlights), value: $viewModel.params.highlights, range: -1...1, defaultValue: 0, format: "%+.2f")
            DarkroomSlider(title: settings.t(.shadows), value: $viewModel.params.shadows, range: -1...1, defaultValue: 0, format: "%+.2f")

            Divider().overlay(DarkroomTheme.hairline)

            sectionTitle(settings.t(.colorBalanceSection))

            Picker("", selection: $viewModel.params.colorBalanceMode) {
                Text(settings.t(.colorBalanceModeCMY)).tag(ColorBalanceMode.cmy)
                Text(settings.t(.colorBalanceModeTempTint)).tag(ColorBalanceMode.tempTint)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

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

            Divider().overlay(DarkroomTheme.hairline)

            sectionTitle(settings.t(.opticsSection))
            DarkroomSlider(title: settings.t(.clarity), value: $viewModel.params.clarity, range: -1...1, defaultValue: 0, format: "%+.0f", multiplier: 100)
            DarkroomSlider(title: settings.t(.sharpness), value: $viewModel.params.sharpness, range: -1...1, defaultValue: 0, format: "%+.0f", multiplier: 100)
            DarkroomSlider(title: settings.t(.blackMist), value: $viewModel.params.mist, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)
            DarkroomSlider(title: settings.t(.vignette), value: $viewModel.params.vignette, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)
        }
    }

    // MARK: - Stage 3: Tone (Curves & Split Toning)

    private var toneStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(settings.t(.toneCurves))
            CurveEditorView(curves: $viewModel.params.curves, settings: settings)

            DarkroomSlider(title: settings.t(.filmFade), value: $viewModel.params.fade, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)

            Divider().overlay(DarkroomTheme.hairline)

            sectionTitle(settings.t(.splitToning))

            VStack(alignment: .leading, spacing: 8) {
                Text(settings.t(.shadowTint))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.85))
                hueSliderRow(settings.t(.hue), hue: $viewModel.params.splitToning.shadowHue)
                DarkroomSlider(title: settings.t(.saturation), value: $viewModel.params.splitToning.shadowSaturation, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)

                Text(settings.t(.highlightTint))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.85))
                    .padding(.top, 4)
                hueSliderRow(settings.t(.hue), hue: $viewModel.params.splitToning.highlightHue)
                DarkroomSlider(title: settings.t(.saturation), value: $viewModel.params.splitToning.highlightSaturation, range: 0...1, defaultValue: 0, format: "%.0f%%", multiplier: 100)

                DarkroomSlider(title: settings.t(.balance), value: $viewModel.params.splitToning.balance, range: -1...1, defaultValue: 0, format: "%+.2f")
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Stage 4: Easel (Crop & Rotate)

    private var easelStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle(settings.t(.stageEasel))

            HStack(spacing: 8) {
                Button {
                    viewModel.rotate90(clockwise: false)
                } label: {
                    Label(settings.t(.rotateCCW), systemImage: "rotate.left")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    viewModel.rotate90(clockwise: true)
                } label: {
                    Label(settings.t(.rotateCW), systemImage: "rotate.right")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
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
                    .font(.system(size: 11))
                    .foregroundStyle(DarkroomTheme.warmStone)
                Spacer()
                Picker("", selection: Binding(
                    get: { viewModel.params.geometry.aspectRatio },
                    set: { viewModel.applyAspectRatio($0) }
                )) {
                    ForEach(CropAspectRatio.allCases) { r in
                        Text(formatLabel(r)).tag(r)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                .controlSize(.small)
            }

            HStack(spacing: 8) {
                Toggle(isOn: $viewModel.isCropping) {
                    Label(viewModel.isCropping ? settings.t(.doneCrop) : settings.t(.cropFrame), systemImage: "crop")
                        .frame(maxWidth: .infinity)
                }
                .toggleStyle(.button)
                .tint(DarkroomTheme.safelightAmber)
                .controlSize(.small)

                Button(settings.t(.reset)) {
                    viewModel.params.geometry.resetCrop()
                    viewModel.params.geometry.straightenDegrees = 0
                    viewModel.params.geometry.rotationSteps90 = 0
                    viewModel.draftCrop = CGRect(x: 0, y: 0, width: 1, height: 1)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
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
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(DarkroomTheme.safelightAmber)
                .frame(width: 2.5, height: 12)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DarkroomTheme.paperIvory)
        }
        .padding(.top, 2)
    }

    private func hueSliderRow(_ title: String, hue: Binding<Float>) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(DarkroomTheme.warmStone)
                Spacer()
                Circle()
                    .fill(Color(hue: Double(hue.wrappedValue), saturation: 0.85, brightness: 0.9))
                    .frame(width: 10, height: 10)
            }
            Slider(value: hue, in: 0...1)
                .tint(Color(hue: Double(hue.wrappedValue), saturation: 0.85, brightness: 0.9))
                .controlSize(.small)
        }
    }
}
