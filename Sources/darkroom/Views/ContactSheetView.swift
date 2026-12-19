import SwiftUI
import DarkroomCore

struct ContactSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @FocusState private var isFocused: Bool
    @State private var hoveredItemURL: URL?
    @State private var lastGridTap: (url: URL, time: Date)?
    @State private var stripTransportOffset: CGFloat = 0
    @State private var syncedCompareLoupeUV: CGPoint?

    var body: some View {
        HStack(spacing: 0) {
            if !viewModel.isFocusCullingMode && viewModel.showRollsSidebar && !viewModel.rolls.isEmpty {
                RollsSidebarView(viewModel: viewModel, settings: settings)
                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(width: 1)
            }

            VStack(spacing: 0) {
                if viewModel.isFocusCullingMode {
                    focusCullingTopBar
                } else {
                    cullingToolbar
                }

                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(height: 1)

                if let roll = viewModel.activeRoll, !roll.isAvailable {
                    offlineRollState(roll)
                } else if viewModel.isCullingSummaryVisible {
                    cullingSummaryView
                } else if viewModel.isCompareMode {
                    compareLightTableView
                } else if viewModel.filteredItems.isEmpty {
                    emptyFilterState
                } else if viewModel.isLoupeMode || viewModel.isFocusCullingMode {
                    loupeLightTable
                } else {
                    contactSheetGrid
                }

                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(height: 1)

                bottomHintBar
            }
            .background(DarkroomTheme.obsidianBg)
        }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onAppear {
            isFocused = true
        }
        .onKeyPress(.escape) {
            if viewModel.isCompareMode {
                viewModel.exitCompareMode()
                return .handled
            } else if viewModel.isCullingSummaryVisible {
                viewModel.isCullingSummaryVisible = false
                return .handled
            } else if viewModel.isFocusCullingMode {
                viewModel.exitFocusCulling()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.leftArrow) {
            if viewModel.isCompareMode {
                viewModel.compareFocusIndex = max(0, viewModel.compareFocusIndex - 1)
                return .handled
            }
            viewModel.isCullingSummaryVisible = false
            viewModel.selectPreviousPhoto()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            if viewModel.isCompareMode {
                viewModel.compareFocusIndex = min(max(0, viewModel.compareURLs.count - 1), viewModel.compareFocusIndex + 1)
                return .handled
            }
            viewModel.isCullingSummaryVisible = false
            viewModel.selectNextPhoto()
            return .handled
        }
        .onKeyPress(.upArrow) {
            if viewModel.isCompareMode {
                viewModel.pickInCompare(at: viewModel.compareFocusIndex)
                return .handled
            } else if viewModel.isFocusCullingMode {
                viewModel.cullCurrentPhoto(as: .picked)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.downArrow) {
            if viewModel.isCompareMode {
                viewModel.eliminateFromCompare(at: viewModel.compareFocusIndex)
                return .handled
            } else if viewModel.isFocusCullingMode {
                viewModel.cullCurrentPhoto(as: .rejected)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.delete) {
            if viewModel.isFocusCullingMode && viewModel.canUndoCull {
                viewModel.undoLastCull()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.return) {
            if viewModel.isCompareMode {
                if viewModel.compareFocusIndex < viewModel.compareURLs.count {
                    let target = viewModel.compareURLs[viewModel.compareFocusIndex]
                    guard !viewModel.isRejected(target) else { return .handled }
                    viewModel.exitCompareMode()
                    viewModel.exitFocusCulling()
                    viewModel.openInDarkroom(target)
                    return .handled
                }
            } else if let url = viewModel.selectedItemURL {
                guard !viewModel.isRejected(url) else { return .handled }
                if viewModel.isFocusCullingMode {
                    viewModel.exitFocusCulling()
                }
                viewModel.openInDarkroom(url)
                return .handled
            }
            return .ignored
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "pPxXuUzZfFcC+=012345")) { press in
            let ch = press.characters.lowercased()
            switch ch {
            case "f":
                if viewModel.isFocusCullingMode {
                    viewModel.exitFocusCulling()
                } else {
                    viewModel.enterFocusCulling()
                }
                return .handled
            case "c":
                if viewModel.filteredItems.count >= 2 || viewModel.isCompareMode {
                    viewModel.toggleCompareMode()
                    return .handled
                }
            case "+", "=":
                if viewModel.isCompareMode {
                    viewModel.addNextToCompare()
                    return .handled
                }
            case "p":
                if viewModel.isCompareMode {
                    viewModel.pickInCompare(at: viewModel.compareFocusIndex)
                } else if viewModel.isFocusCullingMode {
                    viewModel.cullCurrentPhoto(as: .picked)
                } else {
                    viewModel.setFlag(.picked)
                }
                return .handled
            case "x":
                if viewModel.isCompareMode {
                    viewModel.eliminateFromCompare(at: viewModel.compareFocusIndex)
                } else if viewModel.isFocusCullingMode {
                    viewModel.cullCurrentPhoto(as: .rejected)
                } else {
                    viewModel.setFlag(.rejected)
                }
                return .handled
            case "u":
                if !viewModel.isCompareMode {
                    viewModel.setFlag(.unflagged)
                    return .handled
                }
            case "z":
                if viewModel.isLoupeMode || viewModel.isFocusCullingMode || viewModel.isCompareMode {
                    viewModel.toggleOpticalLoupe()
                    return .handled
                }
            case "0", "1", "2", "3", "4", "5":
                if let val = Int(ch) {
                    if viewModel.isCompareMode && val >= 1 && val <= viewModel.compareURLs.count {
                        viewModel.compareFocusIndex = val - 1
                        viewModel.selectedItemURL = viewModel.compareURLs[val - 1]
                        DarkroomFeedback.shared.play(.loupeClick)
                        return .handled
                    } else if !viewModel.isCompareMode {
                        viewModel.setRating(val)
                        return .handled
                    }
                }
            default:
                break
            }
            return .ignored
        }
    }

    // MARK: - Top Culling Bar

    private var cullingToolbar: some View {
        let counts = viewModel.flagCounts
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !viewModel.rolls.isEmpty {
                    DarkroomPillButton(
                        nil,
                        icon: "sidebar.left",
                        style: .ghost,
                        isActive: viewModel.showRollsSidebar,
                        compact: true
                    ) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            viewModel.showRollsSidebar.toggle()
                        }
                    }
                    .help(settings.t(.toggleSidebar))
                }

                // Flag Filter Pills
                HStack(spacing: 4) {
                    filterPill(title: "\(settings.t(.filterAll)) (\(counts.all))", filter: .all, accent: DarkroomTheme.safelightAmber)
                    filterPill(title: "\(settings.t(.filterPicked)) (\(counts.picked))", filter: .picked, accent: DarkroomTheme.pickEmerald)
                    filterPill(title: "\(settings.t(.filterUnflagged)) (\(counts.unflagged))", filter: .unflagged, accent: DarkroomTheme.warmStone)
                    filterPill(title: "\(settings.t(.filterRejected)) (\(counts.rejected))", filter: .rejected, accent: DarkroomTheme.safelightCrimson)
                }

                // Star rating filter
                Menu {
                    Button(settings.t(.minRatingAll)) { viewModel.filter.minRating = 0 }
                    ForEach(1...5, id: \.self) { star in
                        Button("≥ \(String(repeating: "★", count: star))") {
                            viewModel.filter.minRating = star
                        }
                    }
                } label: {
                    DarkroomMenuLabel(
                        title: viewModel.filter.minRating > 0 ? "≥ \(viewModel.filter.minRating)★" : settings.t(.minRatingAll),
                        icon: "star.fill",
                        isActive: viewModel.filter.minRating > 0
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()

                // Search box
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(DarkroomTheme.warmStone)
                    TextField(settings.t(.searchFilename), text: $viewModel.filter.searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 115)
                    if !viewModel.filter.searchText.isEmpty {
                        Button {
                            viewModel.filter.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(DarkroomTheme.warmStone)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(DarkroomTheme.recessBg, in: RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color.white.opacity(0.05), lineWidth: 0.75)
                )

                Spacer(minLength: 8)

                // Light Table / Grid toggle
                DarkroomSegmentedControl(
                    selection: $viewModel.isLoupeMode,
                    options: [
                        DarkroomSegmentOption(value: true, title: settings.t(.loupeView), icon: "light.panel"),
                        DarkroomSegmentOption(value: false, title: settings.t(.gridView), icon: "square.grid.2x2")
                    ],
                    accentColor: DarkroomTheme.safelightAmber,
                    compact: true
                )
                .frame(width: 148)
                .onChange(of: viewModel.isLoupeMode) { _, newVal in
                    if newVal, let url = viewModel.selectedItemURL {
                        viewModel.loadLoupePreview(for: url)
                    }
                }

                if !viewModel.isLoupeMode {
                    DarkroomMiniSlider(value: $viewModel.gridColumnSize, range: 150...340)
                        .frame(width: 74)
                }

                // Single calm entry point into Focus Culling (F)
                if !viewModel.libraryItems.isEmpty {
                    DarkroomPillButton(
                        settings.t(.quickCullBtn),
                        icon: "viewfinder",
                        style: .subtle,
                        compact: true
                    ) {
                        viewModel.enterFocusCulling()
                    }
                }

                // Clean Rejected RAWs button (3-layer safe trash)
                if counts.rejected > 0 {
                    DarkroomPillButton(
                        "\(settings.t(.cleanRejectedBtn)) (\(counts.rejected))",
                        icon: "trash",
                        style: .destructive,
                        compact: true
                    ) {
                        viewModel.showRejectReviewSheet = true
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(DarkroomTheme.panelBg)
    }

    // MARK: - Focus Culling Minimal Top Bar

    private var focusCullingTopBar: some View {
        let list = viewModel.filteredItems
        let counts = viewModel.flagCounts
        let currentIndex = list.firstIndex(where: { $0.url == viewModel.selectedItemURL }).map { $0 + 1 } ?? 0

        return HStack(spacing: 12) {
            HStack(spacing: 8) {
                Text("\(currentIndex) / \(list.count)")
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(DarkroomTheme.paperIvory)

                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(width: 1, height: 12)

                HStack(spacing: 10) {
                    Label("\(counts.picked)", systemImage: "flag.fill")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.pickEmerald)
                    Label("\(counts.rejected)", systemImage: "xmark.circle.fill")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.safelightCrimson)
                }
            }

            Spacer()

            DarkroomPillButton(
                settings.t(.autoAdvanceLabel),
                icon: "forward.end",
                style: .subtle,
                isActive: viewModel.autoAdvanceOnFlag,
                compact: true
            ) {
                viewModel.autoAdvanceOnFlag.toggle()
                DarkroomFeedback.shared.play(.loupeClick)
            }

            if viewModel.canUndoCull {
                DarkroomPillButton(
                    settings.t(.undoCullBtn),
                    icon: "arrow.uturn.backward",
                    style: .ghost,
                    compact: true
                ) {
                    viewModel.undoLastCull()
                }
            }

            if viewModel.isCompareMode {
                if viewModel.compareURLs.count < 4 {
                    DarkroomPillButton(
                        settings.t(.addToCompareBtn),
                        icon: "plus",
                        style: .subtle,
                        compact: true
                    ) {
                        viewModel.addNextToCompare()
                    }
                }
                DarkroomPillButton(
                    settings.t(.exitCompareBtn),
                    icon: "rectangle.split.2x1",
                    style: .prominent,
                    isActive: true,
                    compact: true
                ) {
                    viewModel.exitCompareMode()
                }
            } else if list.count >= 2 {
                DarkroomPillButton(
                    settings.t(.compareBtn),
                    icon: "rectangle.split.2x1",
                    style: .subtle,
                    compact: true
                ) {
                    viewModel.toggleCompareMode()
                }
            }

            DarkroomPillButton(
                viewModel.loupeMagnification.label,
                icon: "magnifyingglass",
                style: .subtle,
                isActive: viewModel.isOpticalLoupeActive,
                compact: true
            ) {
                viewModel.toggleOpticalLoupe()
            }

            DarkroomPillButton(
                settings.t(.exitQuickCullBtn),
                icon: "xmark",
                style: .ghost,
                compact: true
            ) {
                viewModel.exitFocusCulling()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(DarkroomTheme.panelBg)
    }

    // MARK: - 2-4 Frame Light Table Compare & Knockout View

    private var compareLightTableView: some View {
        let urls = viewModel.compareURLs
        let cols: [GridItem] = urls.count <= 2
            ? Array(repeating: GridItem(.flexible(), spacing: 14), count: max(1, urls.count))
            : [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

        return ZStack {
            lightTableSurface

            LoupeZoomGestureOverlay(isActive: viewModel.isOpticalLoupeActive) { up in
                viewModel.stepLoupeMagnification(up: up)
            }

            GeometryReader { geo in
                let rows = urls.count <= 2 ? 1 : 2
                let cellHeight = max(200, (geo.size.height - 36 - CGFloat(rows - 1) * 14) / CGFloat(rows))

                LazyVGrid(columns: cols, spacing: 14) {
                    ForEach(Array(urls.enumerated()), id: \.element) { idx, url in
                        let frameItem = viewModel.libraryItems.first(where: { $0.url == url })
                        let isFocusedSlot = (idx == viewModel.compareFocusIndex)
                        let img = viewModel.compareImages[url] ?? viewModel.thumbnails[url]

                        ZStack {
                            RoundedRectangle(cornerRadius: 8)
                                .fill(Color(red: 0.068, green: 0.068, blue: 0.076))
                                .shadow(color: .black.opacity(0.42), radius: 12, y: 4)

                            if let img {
                                LightTableLoupeView(
                                    image: img,
                                    isRejected: frameItem?.flag == .rejected,
                                    isLoupeActive: viewModel.isOpticalLoupeActive,
                                    magnification: viewModel.loupeMagnification,
                                    isLightTableLit: false,
                                    syncedNormalizedPoint: $syncedCompareLoupeUV
                                )
                                .padding(8)
                            } else {
                                ProgressView()
                            }

                            // Top-left slot number + filename + pick badge
                            VStack {
                                HStack(spacing: 6) {
                                    Text("\(idx + 1)")
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundStyle(isFocusedSlot ? DarkroomTheme.obsidianBg : DarkroomTheme.paperIvory)
                                        .frame(width: 20, height: 20)
                                        .background(
                                            isFocusedSlot ? DarkroomTheme.safelightAmber : Color.black.opacity(0.65),
                                            in: Circle()
                                        )

                                    if let code = frameItem?.frameCode {
                                        Text(code)
                                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.9))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.black.opacity(0.55), in: Capsule())
                                    }

                                    Spacer()

                                    if frameItem?.flag == .picked {
                                        Image(systemName: "flag.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(DarkroomTheme.pickEmerald)
                                            .padding(5)
                                            .background(Color.black.opacity(0.6), in: Circle())
                                    }
                                }
                                .padding(12)

                                Spacer()

                                // Minimalist knockout controls: Pick (✓) or Eliminate (×)
                                HStack(spacing: 8) {
                                    Spacer()
                                    Button {
                                        viewModel.eliminateFromCompare(at: idx)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(DarkroomTheme.safelightCrimson)
                                            .frame(width: 26, height: 26)
                                            .background(Color.black.opacity(0.68), in: Circle())
                                            .overlay(Circle().stroke(DarkroomTheme.safelightCrimson.opacity(0.45), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .help(settings.t(.rejectAction))

                                    Button {
                                        viewModel.pickInCompare(at: idx)
                                    } label: {
                                        Image(systemName: "flag.fill")
                                            .font(.system(size: 10.5, weight: .bold))
                                            .foregroundStyle(
                                                frameItem?.flag == .picked
                                                    ? DarkroomTheme.obsidianBg
                                                    : DarkroomTheme.pickEmerald
                                            )
                                            .frame(width: 26, height: 26)
                                            .background(
                                                frameItem?.flag == .picked
                                                    ? DarkroomTheme.pickEmerald
                                                    : Color.black.opacity(0.68),
                                                in: Circle()
                                            )
                                            .overlay(Circle().stroke(DarkroomTheme.pickEmerald.opacity(0.5), lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                    .help(settings.t(.pickAction))
                                }
                                .padding(12)
                            }
                        }
                        .frame(height: cellHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(
                                    isFocusedSlot
                                        ? DarkroomTheme.safelightAmber.opacity(0.85)
                                        : Color.white.opacity(0.10),
                                    lineWidth: isFocusedSlot ? 2 : 1
                                )
                        )
                        .onTapGesture {
                            viewModel.compareFocusIndex = idx
                            viewModel.selectedItemURL = url
                        }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Focus Culling Completion Summary

    private var cullingSummaryView: some View {
        let counts = viewModel.flagCounts
        return ZStack {
            lightTableSurface

            VStack(spacing: 18) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(DarkroomTheme.safelightAmber)

                VStack(spacing: 6) {
                    Text(settings.t(.cullingDoneTitle))
                        .font(.system(size: 18, weight: .bold, design: .serif))
                        .foregroundStyle(DarkroomTheme.paperIvory)
                    Text(settings.t(.cullingDoneSubtitle))
                        .font(.system(size: 12))
                        .foregroundStyle(DarkroomTheme.warmStone)
                        .multilineTextAlignment(.center)
                }

                HStack(spacing: 24) {
                    summaryCounter(value: counts.picked, label: settings.t(.filterPicked), color: DarkroomTheme.pickEmerald)
                    summaryCounter(value: counts.unflagged, label: settings.t(.filterUnflagged), color: DarkroomTheme.warmStone)
                    summaryCounter(value: counts.rejected, label: settings.t(.filterRejected), color: DarkroomTheme.safelightCrimson)
                }
                .padding(.vertical, 6)

                HStack(spacing: 10) {
                    if counts.rejected > 0 {
                        DarkroomPillButton(
                            "\(settings.t(.cleanRejectedBtn)) (\(counts.rejected))",
                            icon: "trash",
                            style: .destructive
                        ) {
                            viewModel.showRejectReviewSheet = true
                        }
                    }

                    if counts.picked > 0 {
                        DarkroomPillButton(
                            settings.t(.openPickedInDarkroom),
                            icon: "camera.filters",
                            style: .prominent
                        ) {
                            viewModel.filter.flagFilter = .picked
                            viewModel.exitFocusCulling()
                            if let firstPick = viewModel.filteredItems.first?.url {
                                viewModel.openInDarkroom(firstPick)
                            }
                        }
                    }

                    DarkroomPillButton(
                        settings.t(.backToLightTable),
                        style: .subtle
                    ) {
                        viewModel.exitFocusCulling()
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 460)
            .background(DarkroomTheme.panelBg.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(DarkroomTheme.hairline, lineWidth: 1))
            .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func summaryCounter(value: Int, label: String, color: Color) -> some View {
        VStack(spacing: 3) {
            Text("\(value)")
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(DarkroomTheme.warmStone)
        }
    }

    private func filterPill(title: String, filter: FlagFilter, accent: Color) -> some View {
        let active = viewModel.filter.flagFilter == filter
        return Button {
            viewModel.filter.flagFilter = filter
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(active ? accent.opacity(0.18) : DarkroomTheme.cardBg.opacity(0.75))
                .foregroundStyle(active ? accent : DarkroomTheme.warmStone)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(active ? accent.opacity(0.45) : Color.clear, lineWidth: 0.75)
                )
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    // MARK: - 5000K Light Table Surface

    @ViewBuilder
    private var lightTableSurface: some View {
        if viewModel.isLightTableLit {
            ZStack {
                RadialGradient(
                    colors: [
                        Color(red: 0.812, green: 0.792, blue: 0.753),
                        Color(red: 0.702, green: 0.682, blue: 0.639)
                    ],
                    center: .center,
                    startRadius: 40,
                    endRadius: 680
                )
                Rectangle()
                    .stroke(Color.black.opacity(0.22), lineWidth: 12)
                    .blur(radius: 10)
            }
        } else {
            DarkroomTheme.obsidianBg
        }
    }

    // MARK: - Contact Sheet Grid

    private var contactSheetGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: viewModel.gridColumnSize, maximum: viewModel.gridColumnSize + 60), spacing: 16)],
                spacing: 16
            ) {
                ForEach(viewModel.filteredItems) { item in
                    contactSheetCard(item)
                }
            }
            .padding(18)
        }
        .background(DarkroomTheme.obsidianBg)
    }

    private func contactSheetFilmStripRow(_ rowItems: [FilmFrame], cols: Int) -> some View {
        VStack(spacing: 0) {
            LightTableSprocketBar(holeWidth: 8, holeHeight: 11, spacing: 11, cornerRadius: 2.5)
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 4)

            HStack(spacing: 8) {
                ForEach(rowItems) { item in
                    filmStripCell(item)
                }
                if rowItems.count < cols {
                    ForEach(0..<(cols - rowItems.count), id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.horizontal, 10)

            LightTableSprocketBar(holeWidth: 8, holeHeight: 11, spacing: 11, cornerRadius: 2.5)
                .padding(.horizontal, 10)
                .padding(.top, 4)
                .padding(.bottom, 6)
        }
        .background(
            LinearGradient(
                colors: [
                    Color(red: 0.086, green: 0.082, blue: 0.094),
                    Color(red: 0.067, green: 0.063, blue: 0.075)
                ],
                startPoint: .top,
                endPoint: .bottom
            ),
            in: RoundedRectangle(cornerRadius: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.white.opacity(0.06), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.36), radius: 10, y: 4)
    }

    private func filmStripCell(_ item: FilmFrame) -> some View {
        let isSelected = viewModel.selectedItemURL == item.url
        let isHovered = hoveredItemURL == item.url
        let thumb = viewModel.displayThumbnail(for: item.url)

        return VStack(alignment: .leading, spacing: 4) {
            // Top film rebate: amber frame code + badges
            HStack(spacing: 4) {
                Text(item.frameCode)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? DarkroomTheme.safelightAmber : DarkroomTheme.safelightAmber.opacity(0.65))

                Spacer()

                if item.isPrinted {
                    Text(settings.t(.printedBadge))
                        .font(.system(size: 8.5, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(DarkroomTheme.pickEmerald.opacity(0.18))
                        .foregroundStyle(DarkroomTheme.pickEmerald)
                        .clipShape(Capsule())
                } else if item.hasEdits {
                    Text(settings.t(.editedBadge))
                        .font(.system(size: 8.5, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(DarkroomTheme.safelightAmber.opacity(0.18))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .clipShape(Capsule())
                }

                flagBadge(item.flag)
            }

            // Film Frame Image Window
            ZStack {
                Rectangle()
                    .fill(Color.black)

                if let img = thumb {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(item.flag == .rejected ? 0.35 : 1.0)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }

                if item.flag == .rejected {
                    Image(systemName: "xmark")
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(DarkroomTheme.safelightCrimson.opacity(0.85))
                }
            }
            .aspectRatio(3.0 / 2.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 2))
            .overlay(
                RoundedRectangle(cornerRadius: 2)
                    .stroke(
                        isSelected ? DarkroomTheme.safelightAmber : Color.white.opacity(isHovered ? 0.16 : 0.06),
                        lineWidth: isSelected ? 1.75 : 0.75
                    )
            )

            // Bottom film rebate: filename + stars
            HStack(spacing: 4) {
                Text(item.fileName)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.warmStone.opacity(0.85))
                    .lineLimit(1)

                Spacer()

                if item.rating > 0 || isHovered {
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= item.rating ? "star.fill" : "star")
                                .font(.system(size: 8.5))
                                .foregroundStyle(star <= item.rating ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(0.45))
                                .onTapGesture {
                                    viewModel.setRating(item.rating == star ? 0 : star, for: item.url)
                                }
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 3)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredItemURL = hovering ? item.url : (hoveredItemURL == item.url ? nil : hoveredItemURL)
        }
        .onTapGesture {
            let now = Date()
            if let last = lastGridTap,
               last.url == item.url,
               now.timeIntervalSince(last.time) < 0.32 {
                lastGridTap = nil
                viewModel.openInLightTable(item.url)
            } else {
                lastGridTap = (item.url, now)
                viewModel.selectItem(item.url)
            }
        }
        .contextMenu {
            if item.flag != .rejected {
                Button(settings.t(.openInDarkroom)) { viewModel.openInDarkroom(item.url) }
            }
            Divider()
            Button(settings.t(.pickAction)) { viewModel.setFlag(.picked, for: item.url) }
            Button(settings.t(.rejectAction)) { viewModel.setFlag(.rejected, for: item.url) }
            Button(settings.t(.unflagAction)) { viewModel.setFlag(.unflagged, for: item.url) }
        }
    }

    private func contactSheetCard(_ item: FilmFrame) -> some View {
        let isSelected = viewModel.selectedItemURL == item.url
        let isHovered = hoveredItemURL == item.url
        let thumb = viewModel.displayThumbnail(for: item.url)

        return VStack(alignment: .leading, spacing: 7) {
            // 35mm Slide Mount Header
            HStack {
                Text(item.frameCode)
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)

                Spacer()

                if item.isPrinted {
                    Text(settings.t(.printedBadge))
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(DarkroomTheme.pickEmerald.opacity(0.18))
                        .foregroundStyle(DarkroomTheme.pickEmerald)
                        .clipShape(Capsule())
                } else if item.hasEdits {
                    Text(settings.t(.editedBadge))
                        .font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(DarkroomTheme.safelightAmber.opacity(0.18))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .clipShape(Capsule())
                }

                flagBadge(item.flag)
            }

            // Negative / Slide Preview
            ZStack {
                Rectangle()
                    .fill(Color.black)

                if let img = thumb {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(item.flag == .rejected ? 0.35 : 1.0)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }

                if item.flag == .rejected {
                    Image(systemName: "xmark")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(DarkroomTheme.safelightCrimson.opacity(0.85))
                }
            }
            .aspectRatio(3.0 / 2.0, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6))

            // Filename + Star Rating + Quick Culling
            HStack(spacing: 4) {
                Text(item.fileName)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.paperIvory.opacity(0.84))
                    .lineLimit(1)

                Spacer()

                if item.rating > 0 || isHovered {
                    HStack(spacing: 2) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= item.rating ? "star.fill" : "star")
                                .font(.system(size: 9))
                                .foregroundStyle(star <= item.rating ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(0.45))
                                .onTapGesture {
                                    viewModel.setRating(item.rating == star ? 0 : star, for: item.url)
                                }
                        }
                    }
                }
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(
                    isSelected
                        ? DarkroomTheme.elevatedBg
                        : (isHovered ? DarkroomTheme.cardBg.opacity(0.85) : DarkroomTheme.cardBg.opacity(0.42))
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(
                    isSelected ? DarkroomTheme.safelightAmber : Color.white.opacity(isHovered ? 0.08 : 0.0),
                    lineWidth: isSelected ? 1.5 : 0.75
                )
        )
        .shadow(
            color: isSelected ? DarkroomTheme.safelightAmber.opacity(0.14) : .black.opacity(0.28),
            radius: isSelected ? 8 : 4,
            y: 2
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { hovering in
            hoveredItemURL = hovering ? item.url : (hoveredItemURL == item.url ? nil : hoveredItemURL)
        }
        .onTapGesture {
            let now = Date()
            if let last = lastGridTap,
               last.url == item.url,
               now.timeIntervalSince(last.time) < 0.32 {
                lastGridTap = nil
                viewModel.openInLightTable(item.url)
            } else {
                lastGridTap = (item.url, now)
                viewModel.selectItem(item.url)
            }
        }
        .contextMenu {
            if item.flag != .rejected {
                Button(settings.t(.openInDarkroom)) { viewModel.openInDarkroom(item.url) }
            }
            Divider()
            Button(settings.t(.pickAction)) { viewModel.setFlag(.picked, for: item.url) }
            Button(settings.t(.rejectAction)) { viewModel.setFlag(.rejected, for: item.url) }
            Button(settings.t(.unflagAction)) { viewModel.setFlag(.unflagged, for: item.url) }
        }
    }

    @ViewBuilder
    private func flagBadge(_ flag: PickFlag) -> some View {
        switch flag {
        case .picked:
            Image(systemName: "flag.fill")
                .font(.system(size: 10))
                .foregroundStyle(DarkroomTheme.pickEmerald)
        case .rejected:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 10))
                .foregroundStyle(DarkroomTheme.safelightCrimson)
        case .unflagged:
            EmptyView()
        }
    }

    // MARK: - Loupe Light Table Mode

    private var loupeLightTable: some View {
        VStack(spacing: 0) {
            ZStack {
                lightTableSurface

                LoupeZoomGestureOverlay(isActive: viewModel.isOpticalLoupeActive) { up in
                    viewModel.stepLoupeMagnification(up: up)
                }

                if let item = viewModel.selectedLibraryItem {
                    let devImg = (viewModel.isLightTableShowDeveloped && viewModel.developedLoupeImageURL == item.url)
                        ? viewModel.developedLoupeImage
                        : nil
                    let hiImg = (viewModel.loupeImageURL == item.url) ? viewModel.loupeImage : nil
                    let devFallback = viewModel.isLightTableShowDeveloped ? viewModel.developedThumbnails[item.url] : nil
                    let displayImg = devImg ?? hiImg ?? devFallback ?? viewModel.thumbnails[item.url]
                    if viewModel.isLightTableLit {
                        let appliedStock = viewModel.isLightTableShowDeveloped ? viewModel.appliedFilmStock(for: item.url) : nil
                        SingleSlideLightTableView(
                            item: item,
                            image: displayImg,
                            rollTitle: viewModel.activeRoll?.title ?? "DARKROOM",
                            filmStock: appliedStock,
                            captureDate: viewModel.captureDates[item.url],
                            isLoupeActive: viewModel.isOpticalLoupeActive,
                            magnification: viewModel.loupeMagnification,
                            navigationDirection: viewModel.navigationDirection,
                            transitionToken: viewModel.frameTransitionToken
                        )
                    } else if let img = displayImg {
                        LightTableLoupeView(
                            image: img,
                            isRejected: item.flag == .rejected,
                            isLoupeActive: viewModel.isOpticalLoupeActive,
                            magnification: viewModel.loupeMagnification,
                            isLightTableLit: false
                        )
                        .padding(24)
                    } else {
                        ProgressView()
                    }

                    // Brief tactile flag stamp overlay during Focus Culling auto-advance
                    if let feedbackFlag = viewModel.focusCullingFeedbackFlag, feedbackFlag != .unflagged {
                        VStack {
                            Spacer()
                            HStack {
                                Spacer()
                                HStack(spacing: 6) {
                                    Image(systemName: feedbackFlag == .picked ? "flag.fill" : "xmark.circle.fill")
                                        .font(.system(size: 13, weight: .bold))
                                    Text(feedbackFlag == .picked ? settings.t(.filterPicked) : settings.t(.filterRejected))
                                        .font(.system(size: 12, weight: .semibold))
                                }
                                .foregroundStyle(feedbackFlag == .picked ? DarkroomTheme.pickEmerald : DarkroomTheme.safelightCrimson)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(DarkroomTheme.obsidianBg.opacity(0.84), in: Capsule())
                                .overlay(
                                    Capsule().stroke(
                                        (feedbackFlag == .picked ? DarkroomTheme.pickEmerald : DarkroomTheme.safelightCrimson).opacity(0.5),
                                        lineWidth: 1
                                    )
                                )
                                .padding(20)
                            }
                        }
                        .transition(.opacity)
                        .allowsHitTesting(false)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if !viewModel.isFocusCullingMode {
            if let item = viewModel.selectedLibraryItem {
                HStack(spacing: 10) {
                    Text("\(item.frameCode)  •  \(item.fileName)")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.paperIvory)

                    HStack(spacing: 2.5) {
                        ForEach(1...5, id: \.self) { star in
                            Image(systemName: star <= item.rating ? "star.fill" : "star")
                                .font(.system(size: 10))
                                .foregroundStyle(star <= item.rating ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(0.42))
                                .onTapGesture {
                                    viewModel.setRating(item.rating == star ? 0 : star, for: item.url)
                                }
                        }
                    }

                    Spacer()

                    // Viewing tools group
                    HStack(spacing: 6) {
                        if item.hasEdits {
                            if viewModel.isRenderingLoupeDeveloped {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                            DarkroomPillButton(
                                viewModel.isLightTableShowDeveloped ? settings.t(.lightTableShowDeveloped) : settings.t(.lightTableShowOriginal),
                                icon: viewModel.isLightTableShowDeveloped ? "circle.lefthalf.filled" : "circle",
                                style: .subtle,
                                isActive: viewModel.isLightTableShowDeveloped,
                                compact: true
                            ) {
                                viewModel.isLightTableShowDeveloped.toggle()
                                DarkroomFeedback.shared.play(.loupeClick)
                            }
                        }

                        DarkroomPillButton(
                            nil,
                            icon: viewModel.isLightTableLit ? "light.panel.fill" : "light.panel",
                            style: .subtle,
                            isActive: viewModel.isLightTableLit,
                            compact: true
                        ) {
                            withAnimation(.easeInOut(duration: 0.25)) {
                                viewModel.isLightTableLit.toggle()
                            }
                            DarkroomFeedback.shared.play(.lightSwitch)
                        }
                        .help(settings.t(.lightTableBacklightHint))

                        DarkroomPillButton(
                            viewModel.loupeMagnification.label,
                            icon: "magnifyingglass",
                            style: .subtle,
                            isActive: viewModel.isOpticalLoupeActive,
                            compact: true
                        ) {
                            viewModel.toggleOpticalLoupe()
                        }
                        .help(settings.t(.opticalLoupeHint))
                        .contextMenu {
                            ForEach(LoupeMagnification.allCases) { mag in
                                Button(mag.label) {
                                    viewModel.loupeMagnification = mag
                                    viewModel.isOpticalLoupeActive = true
                                }
                            }
                        }
                    }

                    Rectangle()
                        .fill(DarkroomTheme.hairline)
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 2)

                    // Culling & Develop actions group
                    HStack(spacing: 6) {
                        DarkroomPillButton(
                            settings.t(.filterPicked),
                            icon: item.flag == .picked ? "flag.fill" : "flag",
                            style: .subtle,
                            isActive: item.flag == .picked,
                            compact: true
                        ) {
                            viewModel.setFlag(item.flag == .picked ? .unflagged : .picked, for: item.url)
                        }

                        DarkroomPillButton(
                            settings.t(.filterRejected),
                            icon: item.flag == .rejected ? "xmark.circle.fill" : "xmark.circle",
                            style: item.flag == .rejected ? .destructive : .subtle,
                            compact: true
                        ) {
                            viewModel.setFlag(item.flag == .rejected ? .unflagged : .rejected, for: item.url)
                        }

                        DarkroomPillButton(
                            settings.t(.openInDarkroom),
                            icon: "camera.filters",
                            style: .prominent,
                            compact: true
                        ) {
                            viewModel.openInDarkroom(item.url)
                        }
                        .disabled(item.flag == .rejected)
                        .opacity(item.flag == .rejected ? 0.35 : 1.0)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(DarkroomTheme.panelBg)
            }

            Rectangle()
                .fill(DarkroomTheme.hairline)
                .frame(height: 1)

            FilmstripView(viewModel: viewModel, settings: settings)
            }
        }
    }

    private func offlineRollState(_ roll: FilmRoll) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "externaldrive.badge.xmark")
                .font(.system(size: 40))
                .foregroundStyle(DarkroomTheme.safelightCrimson.opacity(0.85))
            Text(settings.t(.rollOffline))
                .font(.headline)
                .foregroundStyle(DarkroomTheme.paperIvory)
            Text(settings.t(.rollOfflineHint))
                .font(.caption)
                .foregroundStyle(DarkroomTheme.warmStone)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            DarkroomPillButton(
                settings.t(.finishRoll),
                style: .destructive
            ) {
                viewModel.closeRoll(roll.id)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DarkroomTheme.obsidianBg)
    }

    private var emptyFilterState: some View {
        VStack(spacing: 12) {
            Image(systemName: "film")
                .font(.system(size: 36))
                .foregroundStyle(DarkroomTheme.warmStone)
            Text(settings.t(.noMatchingFrames))
                .font(.subheadline)
                .foregroundStyle(DarkroomTheme.warmStone)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DarkroomTheme.obsidianBg)
    }

    private var bottomHintBar: some View {
        let hintText: String = {
            if viewModel.isCompareMode {
                return settings.t(.compareModeHint)
            } else if viewModel.isFocusCullingMode {
                return settings.t(.focusCullingHint)
            } else {
                return settings.t(.cullingShortcutsHint)
            }
        }()
        return HStack {
            Text(hintText)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DarkroomTheme.warmStone.opacity(0.8))
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(DarkroomTheme.panelBg)
    }
}

// MARK: - Light Table Optical Loupe

private struct LightTableLoupeView: View {
    let image: NSImage
    let isRejected: Bool
    let isLoupeActive: Bool
    let magnification: LoupeMagnification
    let isLightTableLit: Bool
    var syncedNormalizedPoint: Binding<CGPoint?>? = nil

    @State private var hoverPoint: CGPoint?

    private let loupeDiameter: CGFloat = 236

    var body: some View {
        GeometryReader { geo in
            let containerSize = geo.size
            let mountPad: CGFloat = isLightTableLit ? 12 : 0
            let availableSize = CGSize(
                width: max(1, containerSize.width - mountPad * 2),
                height: max(1, containerSize.height - mountPad * 2)
            )
            let fittedSize = fittedImageSize(for: image.size, in: availableSize)
            let imageOrigin = CGPoint(
                x: (containerSize.width - fittedSize.width) * 0.5,
                y: (containerSize.height - fittedSize.height) * 0.5
            )
            let imageRect = CGRect(origin: imageOrigin, size: fittedSize)
            let activePoint: CGPoint? = {
                if let synced = syncedNormalizedPoint?.wrappedValue {
                    return CGPoint(
                        x: imageOrigin.x + synced.x * fittedSize.width,
                        y: imageOrigin.y + synced.y * fittedSize.height
                    )
                }
                return hoverPoint
            }()

            ZStack {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: fittedSize.width, height: fittedSize.height)
                    .padding(mountPad)
                    .background(
                        isLightTableLit
                            ? RoundedRectangle(cornerRadius: 6)
                                .fill(Color(red: 0.078, green: 0.078, blue: 0.090))
                                .shadow(color: .black.opacity(0.38), radius: 14, y: 5)
                            : nil
                    )
                    .opacity(isRejected ? 0.45 : 1.0)

                if isLoupeActive, let pt = activePoint, imageRect.insetBy(dx: -1, dy: -1).contains(pt) {
                    let mag = magnification.factor
                    let relX = max(0, min(fittedSize.width, pt.x - imageOrigin.x))
                    let relY = max(0, min(fittedSize.height, pt.y - imageOrigin.y))
                    let zoomedW = fittedSize.width * mag
                    let zoomedH = fittedSize.height * mag
                    let lensSize = loupeDiameter - 12

                    ZStack {
                        // Zoomed optical glass interior
                        ZStack {
                            (isLightTableLit ? Color(red: 0.078, green: 0.078, blue: 0.090) : DarkroomTheme.obsidianBg)
                            Image(nsImage: image)
                                .resizable()
                                .frame(width: zoomedW, height: zoomedH)
                                .offset(
                                    x: zoomedW * 0.5 - relX * mag,
                                    y: zoomedH * 0.5 - relY * mag
                                )
                                .opacity(isRejected ? 0.45 : 1.0)
                        }
                        .frame(width: lensSize, height: lensSize)
                        .clipShape(Circle())
                        .overlay(
                            Circle()
                                .stroke(
                                    RadialGradient(
                                        colors: [.clear, .black.opacity(0.24)],
                                        center: .center,
                                        startRadius: lensSize * 0.35,
                                        endRadius: lensSize * 0.5
                                    ),
                                    lineWidth: 16
                                )
                                .clipShape(Circle())
                        )

                        // Matte anodized black-aluminum barrel ring
                        Circle()
                            .stroke(Color(red: 0.078, green: 0.078, blue: 0.090), lineWidth: 6.5)
                            .frame(width: loupeDiameter - 6.5, height: loupeDiameter - 6.5)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(0.11), lineWidth: 0.75)
                                    .frame(width: loupeDiameter, height: loupeDiameter)
                            )
                            .overlay(
                                Circle()
                                    .stroke(DarkroomTheme.safelightAmber.opacity(0.28), lineWidth: 0.75)
                                    .frame(width: lensSize, height: lensSize)
                            )

                        // Bottom barrel magnification engraving
                        Text(magnification.label)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(DarkroomTheme.safelightAmber)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color(red: 0.078, green: 0.078, blue: 0.090), in: Capsule())
                            .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 0.75))
                            .offset(y: loupeDiameter * 0.5 - 1)
                    }
                    .shadow(color: .black.opacity(0.65), radius: 14, y: 5)
                    .position(pt)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: containerSize.width, height: containerSize.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    hoverPoint = location
                    if let binding = syncedNormalizedPoint {
                        if imageRect.contains(location) && fittedSize.width > 1 && fittedSize.height > 1 {
                            binding.wrappedValue = CGPoint(
                                x: (location.x - imageOrigin.x) / fittedSize.width,
                                y: (location.y - imageOrigin.y) / fittedSize.height
                            )
                        } else {
                            binding.wrappedValue = nil
                        }
                    }
                case .ended:
                    hoverPoint = nil
                    syncedNormalizedPoint?.wrappedValue = nil
                }
            }
        }
    }

    private func fittedImageSize(for imgSize: CGSize, in container: CGSize) -> CGSize {
        guard imgSize.width > 0, imgSize.height > 0, container.width > 0, container.height > 0 else {
            return container
        }
        let scale = min(container.width / imgSize.width, container.height / imgSize.height)
        return CGSize(width: imgSize.width * scale, height: imgSize.height * scale)
    }
}

/// Transparent pass-through overlay that captures trackpad pinch (`magnify`) and mouse wheel / vertical
/// trackpad scroll events over the Light Table canvas to step Optical Loupe magnification without
/// blocking SwiftUI hover tracking, clicks, or bottom filmstrip scrolling.
private struct LoupeZoomGestureOverlay: NSViewRepresentable {
    let isActive: Bool
    let onStep: (Bool) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(isActive: isActive, onStep: onStep)
    }

    func makeNSView(context: Context) -> PassThroughNSView {
        let view = PassThroughNSView()
        context.coordinator.hostView = view
        context.coordinator.update(isActive: isActive, onStep: onStep)
        return view
    }

    func updateNSView(_ nsView: PassThroughNSView, context: Context) {
        context.coordinator.hostView = nsView
        context.coordinator.update(isActive: isActive, onStep: onStep)
    }

    static func dismantleNSView(_ nsView: PassThroughNSView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    final class PassThroughNSView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor
    final class Coordinator {
        weak var hostView: NSView?
        var isActive: Bool
        var onStep: (Bool) -> Void
        private var monitor: Any?
        private var magnifyAccum: CGFloat = 0
        private var scrollAccum: CGFloat = 0

        init(isActive: Bool, onStep: @escaping (Bool) -> Void) {
            self.isActive = isActive
            self.onStep = onStep
        }

        func update(isActive: Bool, onStep: @escaping (Bool) -> Void) {
            self.isActive = isActive
            self.onStep = onStep
            if isActive {
                installIfNeeded()
            } else {
                teardown()
            }
        }

        private func installIfNeeded() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.magnify, .scrollWheel]) { [weak self] event in
                guard let self, self.isActive,
                      let view = self.hostView,
                      let win = view.window,
                      event.window === win else {
                    return event
                }
                let pt = view.convert(event.locationInWindow, from: nil)
                guard view.bounds.contains(pt) else { return event }

                switch event.type {
                case .magnify:
                    if event.phase == .began {
                        self.magnifyAccum = 0
                    }
                    self.magnifyAccum += event.magnification
                    let threshold: CGFloat = 0.14
                    if self.magnifyAccum >= threshold {
                        self.magnifyAccum = 0
                        self.onStep(true)
                    } else if self.magnifyAccum <= -threshold {
                        self.magnifyAccum = 0
                        self.onStep(false)
                    }
                    if event.phase == .ended || event.phase == .cancelled {
                        self.magnifyAccum = 0
                    }
                    return nil

                case .scrollWheel:
                    if !event.hasPreciseScrollingDeltas {
                        let delta = event.scrollingDeltaY
                        if delta > 0.1 {
                            self.onStep(true)
                            return nil
                        } else if delta < -0.1 {
                            self.onStep(false)
                            return nil
                        }
                    } else {
                        guard event.momentumPhase.isEmpty else { return nil }
                        if event.phase == .began || event.phase == .ended || event.phase == .cancelled {
                            self.scrollAccum = 0
                        }
                        if abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
                            self.scrollAccum += event.scrollingDeltaY
                            let threshold: CGFloat = 18.0
                            if self.scrollAccum >= threshold {
                                self.scrollAccum = 0
                                self.onStep(true)
                            } else if self.scrollAccum <= -threshold {
                                self.scrollAccum = 0
                                self.onStep(false)
                            }
                            return nil
                        }
                    }
                    return event

                default:
                    return event
                }
            }
        }

        func teardown() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            magnifyAccum = 0
            scrollAccum = 0
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}

// MARK: - Translucent 35mm Sprocket Bar & Continuous Film Transport

private struct LightTableSprocketBar: View {
    var holeWidth: CGFloat = 11
    var holeHeight: CGFloat = 15
    var spacing: CGFloat = 15
    var cornerRadius: CGFloat = 3

    var body: some View {
        GeometryReader { geo in
            let step = holeWidth + spacing
            let count = max(1, Int(geo.size.width / step) + 2)
            HStack(spacing: spacing) {
                ForEach(0..<count, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.81, green: 0.79, blue: 0.75),
                                    Color(red: 0.72, green: 0.70, blue: 0.66)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: holeWidth, height: holeHeight)
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius)
                                .stroke(Color.black.opacity(0.55), lineWidth: 0.9)
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
        }
        .frame(height: holeHeight + 4)
    }
}

private struct SingleSlideLightTableView: View {
    let item: FilmFrame
    let image: NSImage?
    let rollTitle: String
    let filmStock: CuratedFilmStock?
    let captureDate: String?
    let isLoupeActive: Bool
    let magnification: LoupeMagnification
    let navigationDirection: Int
    let transitionToken: Int

    @State private var transportOffset: CGFloat = 0
    @State private var lastTransitionTime: Date = .distantPast

    private var frameNum: String {
        String(format: "%02d", item.frameNumber)
    }

    private var edgeStyle: (primary: String, secondary: String, ink: Color) {
        guard let stock = filmStock else {
            return (
                "DARKROOM SAFETY FILM",
                rollTitle.uppercased(),
                Color(red: 0.90, green: 0.62, blue: 0.22).opacity(0.92)
            )
        }

        let cleanModel = stripBrandPrefix(stock.name, brand: stock.brand).uppercased()
        let isBW = stock.category == .blackAndWhite
        let silverInk = Color(red: 0.84, green: 0.83, blue: 0.79).opacity(0.90)

        switch stock.brand.lowercased() {
        case "darkroom":
            return (
                "DARKROOM  \(cleanModel)",
                "STANDARD  \(stock.code)",
                Color(red: 0.90, green: 0.62, blue: 0.22).opacity(0.92)
            )
        case "kodak":
            return (
                "KODAK \(cleanModel)",
                "SAFETY FILM  \(stock.code)",
                isBW ? silverInk : Color(red: 0.93, green: 0.67, blue: 0.22).opacity(0.94)
            )
        case "fuji":
            return (
                "FUJIFILM  \(cleanModel)",
                stock.code,
                isBW ? silverInk : Color(red: 0.90, green: 0.72, blue: 0.28).opacity(0.92)
            )
        case "ilford":
            return (
                "ILFORD  \(cleanModel)",
                "PAN  \(stock.code)",
                silverInk
            )
        case "agfa":
            return (
                "AGFAPHOTO  \(cleanModel)",
                stock.code,
                isBW ? silverInk : Color(red: 0.88, green: 0.50, blue: 0.28).opacity(0.92)
            )
        case "polaroid":
            return (
                "POLAROID  \(cleanModel)",
                stock.code,
                Color(red: 0.85, green: 0.84, blue: 0.81).opacity(0.88)
            )
        case "rollei":
            return (
                "ROLLEI  \(cleanModel)",
                stock.code,
                silverInk
            )
        case "lomography":
            return (
                "LOMOGRAPHY  \(cleanModel)",
                stock.code,
                isBW ? silverInk : Color(red: 0.91, green: 0.60, blue: 0.26).opacity(0.92)
            )
        default:
            return (
                cleanModel,
                stock.code,
                Color(red: 0.90, green: 0.62, blue: 0.22).opacity(0.92)
            )
        }
    }

    private func stripBrandPrefix(_ name: String, brand: String) -> String {
        let lowerName = name.lowercased()
        let lowerBrand = brand.lowercased()
        if lowerName.hasPrefix(lowerBrand + " ") {
            return String(name.dropFirst(brand.count + 1))
        }
        return name
    }

    private var edgeInk: Color {
        edgeStyle.ink
    }

    var body: some View {
        GeometryReader { geo in
            let padV: CGFloat = 14
            let padH: CGFloat = 22
            let rebateThickness: CGFloat = 44
            let endBorder: CGFloat = 10

            let imgAspect: CGFloat = {
                if let img = image, img.size.width > 0, img.size.height > 0 {
                    return img.size.width / img.size.height
                }
                return 1.5
            }()
            let isPortrait = imgAspect < 0.98

            let maxImgW = max(160, geo.size.width - padH * 2 - (isPortrait ? rebateThickness * 2 : endBorder * 2))
            let maxImgH = max(140, geo.size.height - padV * 2 - (isPortrait ? endBorder * 2 : rebateThickness * 2))

            let fitScale = min(maxImgW / imgAspect, maxImgH)
            let photoW = fitScale * imgAspect
            let photoH = fitScale

            ZStack {
                Group {
                    if isPortrait {
                        portraitSlide(
                            photoW: photoW,
                            photoH: photoH,
                            endBorder: endBorder,
                            rebateWidth: rebateThickness
                        )
                    } else {
                        landscapeSlide(
                            photoW: photoW,
                            photoH: photoH,
                            sideBorder: endBorder
                        )
                    }
                }
                .background(Color(red: 0.055, green: 0.055, blue: 0.062))
                .clipShape(RoundedRectangle(cornerRadius: 2))
                .shadow(color: .black.opacity(0.45), radius: 18, y: 7)
                .offset(x: transportOffset)
                .onChange(of: transitionToken) { _, _ in
                    let now = Date()
                    let dt = now.timeIntervalSince(lastTransitionTime)
                    lastTransitionTime = now
                    if dt > 0.16 {
                        transportOffset = CGFloat(navigationDirection) * 48
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            transportOffset = 0
                        }
                    } else {
                        transportOffset = 0
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    private func landscapeSlide(photoW: CGFloat, photoH: CGFloat, sideBorder: CGFloat) -> some View {
        let totalW = photoW + sideBorder * 2
        let holeCount = max(6, min(9, Int((totalW / 76.0).rounded())))

        return VStack(spacing: 0) {
            HStack {
                Text(edgeStyle.primary)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                    .lineLimit(1)
                Spacer()
                Text(edgeStyle.secondary)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.2)
                    .lineLimit(1)
            }
            .foregroundStyle(edgeInk)
            .padding(.horizontal, 14)
            .padding(.top, 5)
            .padding(.bottom, 4)

            SingleFrameSprocketRow(count: holeCount, holeWidth: 14, holeHeight: 20, cornerRadius: 4, isVertical: false)
                .padding(.horizontal, 14)
                .padding(.bottom, 7)

            photoWindow(width: photoW, height: photoH)
                .padding(.horizontal, sideBorder)

            SingleFrameSprocketRow(count: holeCount, holeWidth: 14, holeHeight: 20, cornerRadius: 4, isVertical: false)
                .padding(.horizontal, 14)
                .padding(.top, 7)
                .padding(.bottom, 4)

            HStack(spacing: 16) {
                frameMarker(frameNum)
                frameMarker(item.frameCode)
                Spacer()
                if let date = captureDate {
                    QuartzDateStampView(dateString: date)
                }
            }
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .foregroundStyle(edgeInk)
            .padding(.horizontal, 14)
            .padding(.bottom, 5)
        }
        .frame(width: totalW)
    }

    private func portraitSlide(photoW: CGFloat, photoH: CGFloat, endBorder: CGFloat, rebateWidth: CGFloat) -> some View {
        let totalH = photoH + endBorder * 2
        let holeCount = max(6, min(9, Int((totalH / 76.0).rounded())))

        return HStack(spacing: 0) {
            // Left vertical edge: rotated lettering + vertical column of horizontal 35mm sprockets
            HStack(spacing: 0) {
                rotatedEdgeStrip(height: totalH - 24, angle: -90) {
                    HStack {
                        Text(edgeStyle.primary)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                            .lineLimit(1)
                        Spacer()
                        Text(edgeStyle.secondary)
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.2)
                            .lineLimit(1)
                    }
                    .foregroundStyle(edgeInk)
                }
                .frame(width: 15, height: totalH - 24)
                .padding(.leading, 4)

                SingleFrameSprocketRow(count: holeCount, holeWidth: 20, holeHeight: 14, cornerRadius: 4, isVertical: true)
                    .padding(.vertical, 14)
                    .padding(.leading, 3)
                    .padding(.trailing, 7)
            }
            .frame(width: rebateWidth, height: totalH)

            photoWindow(width: photoW, height: photoH)
                .padding(.vertical, endBorder)

            // Right vertical edge: vertical column of sprockets + rotated frame numbers
            HStack(spacing: 0) {
                SingleFrameSprocketRow(count: holeCount, holeWidth: 20, holeHeight: 14, cornerRadius: 4, isVertical: true)
                    .padding(.vertical, 14)
                    .padding(.leading, 7)
                    .padding(.trailing, 3)

                rotatedEdgeStrip(height: totalH - 24, angle: 90) {
                    HStack(spacing: 14) {
                        frameMarker(frameNum)
                        frameMarker(item.frameCode)
                        Spacer()
                        if let date = captureDate {
                            QuartzDateStampView(dateString: date)
                        }
                    }
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(edgeInk)
                }
                .frame(width: 15, height: totalH - 24)
                .padding(.trailing, 4)
            }
            .frame(width: rebateWidth, height: totalH)
        }
        .frame(height: totalH)
    }

    private func photoWindow(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            Color.black
            if let img = image {
                LightTableLoupeView(
                    image: img,
                    isRejected: item.flag == .rejected,
                    isLoupeActive: isLoupeActive,
                    magnification: magnification,
                    isLightTableLit: false
                )
            } else {
                ProgressView()
            }
        }
        .frame(width: width, height: height)
    }

    private func frameMarker(_ label: String) -> some View {
        HStack(spacing: 4) {
            Text("▸")
            Text(label)
            RoundedRectangle(cornerRadius: 1)
                .fill(edgeInk)
                .frame(width: 7, height: 7)
        }
    }

    private func rotatedEdgeStrip<Content: View>(height: CGFloat, angle: Double, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: height, height: 15)
            .rotationEffect(.degrees(angle))
            .frame(width: 15, height: height)
    }
}

private struct SingleFrameSprocketRow: View {
    let count: Int
    let holeWidth: CGFloat
    let holeHeight: CGFloat
    let cornerRadius: CGFloat
    let isVertical: Bool

    var body: some View {
        if isVertical {
            VStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { i in
                    holeShape
                    if i < count - 1 {
                        Spacer(minLength: 4)
                    }
                }
            }
        } else {
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { i in
                    holeShape
                    if i < count - 1 {
                        Spacer(minLength: 4)
                    }
                }
            }
        }
    }

    private var holeShape: some View {
        RoundedRectangle(cornerRadius: cornerRadius)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.82, green: 0.80, blue: 0.76),
                        Color(red: 0.73, green: 0.71, blue: 0.67)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: holeWidth, height: holeHeight)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Color.black.opacity(0.55), lineWidth: 1)
            )
    }
}

// MARK: - 90s Quartz Date Back 7-Segment LED Stamp

private struct QuartzDateStampView: View {
    let dateString: String // "YYYY.MM.DD"

    private var formattedStamp: String {
        let parts = dateString.split(separator: ".")
        guard parts.count == 3,
              let yy = parts[0].suffix(2) as Substring?,
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return dateString
        }
        return String(format: "'%@ %2d %2d", String(yy), m, d)
    }

    private var characters: [Character] {
        Array(formattedStamp)
    }

    private let digitW: CGFloat = 6.0
    private let digitH: CGFloat = 10.4
    private let charStep: CGFloat = 7.5

    var body: some View {
        let chars = characters
        let totalW = max(1, CGFloat(chars.count) * charStep)

        Canvas { ctx, _ in
            let coreColor = Color(red: 1.0, green: 0.60, blue: 0.22).opacity(0.95)
            let thickness: CGFloat = 1.25
            let slant: CGFloat = 0.75

            for (idx, ch) in chars.enumerated() {
                let ox = CGFloat(idx) * charStep + 1.0
                if ch == " " { continue }
                if ch == "'" {
                    var tick = Path()
                    tick.addRoundedRect(
                        in: CGRect(x: ox + digitW * 0.68, y: 1.2, width: thickness, height: 2.6),
                        cornerSize: CGSize(width: 0.5, height: 0.5)
                    )
                    ctx.fill(tick, with: .color(coreColor))
                    continue
                }
                guard let d = ch.wholeNumberValue else { continue }
                let mask = segmentMask(for: d)
                drawDigit(mask: mask, at: CGPoint(x: ox, y: 1.6), w: digitW, h: digitH - 1.2, t: thickness, slant: slant, in: &ctx, color: coreColor)
            }
        }
        .frame(width: totalW + 2.0, height: digitH + 2.4)
        .shadow(color: Color(red: 1.0, green: 0.36, blue: 0.08).opacity(0.75), radius: 2.2)
    }

    // Segments bitmask: 0=top, 1=topRight, 2=botRight, 3=bot, 4=botLeft, 5=topLeft, 6=mid
    private func segmentMask(for digit: Int) -> Int {
        switch digit {
        case 0: return 0b0111111
        case 1: return 0b0000110
        case 2: return 0b1011011
        case 3: return 0b1001111
        case 4: return 0b1100110
        case 5: return 0b1101101
        case 6: return 0b1111101
        case 7: return 0b0000111
        case 8: return 0b1111111
        case 9: return 0b1101111
        default: return 0
        }
    }

    private func drawDigit(
        mask: Int,
        at origin: CGPoint,
        w: CGFloat,
        h: CGFloat,
        t: CGFloat,
        slant: CGFloat,
        in ctx: inout GraphicsContext,
        color: Color
    ) {
        let halfH = h * 0.5
        let gap: CGFloat = 0.65

        func strokeSeg(_ p1: CGPoint, _ p2: CGPoint) {
            var p = Path()
            p.move(to: p1)
            p.addLine(to: p2)
            ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: t, lineCap: .round))
        }

        let topY = origin.y
        let midY = origin.y + halfH
        let botY = origin.y + h

        // Slight italic slant like real quartz date back LEDs
        let xT0 = origin.x + slant
        let xT1 = origin.x + w + slant
        let xM0 = origin.x + slant * 0.5
        let xM1 = origin.x + w + slant * 0.5
        let xB0 = origin.x
        let xB1 = origin.x + w

        if (mask & (1 << 0)) != 0 { strokeSeg(CGPoint(x: xT0 + gap, y: topY), CGPoint(x: xT1 - gap, y: topY)) }
        if (mask & (1 << 1)) != 0 { strokeSeg(CGPoint(x: xT1, y: topY + gap), CGPoint(x: xM1, y: midY - gap)) }
        if (mask & (1 << 2)) != 0 { strokeSeg(CGPoint(x: xM1, y: midY + gap), CGPoint(x: xB1, y: botY - gap)) }
        if (mask & (1 << 3)) != 0 { strokeSeg(CGPoint(x: xB0 + gap, y: botY), CGPoint(x: xB1 - gap, y: botY)) }
        if (mask & (1 << 4)) != 0 { strokeSeg(CGPoint(x: xM0, y: midY + gap), CGPoint(x: xB0, y: botY - gap)) }
        if (mask & (1 << 5)) != 0 { strokeSeg(CGPoint(x: xT0, y: topY + gap), CGPoint(x: xM0, y: midY - gap)) }
        if (mask & (1 << 6)) != 0 { strokeSeg(CGPoint(x: xM0 + gap, y: midY), CGPoint(x: xM1 - gap, y: midY)) }
    }
}
