import SwiftUI
import DarkroomCore

struct ContactSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @FocusState private var isFocused: Bool
    @State private var hoveredItemURL: URL?
    @State private var stripTransportOffset: CGFloat = 0

    var body: some View {
        HStack(spacing: 0) {
            if viewModel.showRollsSidebar && !viewModel.rolls.isEmpty {
                RollsSidebarView(viewModel: viewModel, settings: settings)
                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(width: 1)
            }

            VStack(spacing: 0) {
                cullingToolbar

                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(height: 1)

                if let roll = viewModel.activeRoll, !roll.isAvailable {
                    offlineRollState(roll)
                } else if viewModel.filteredItems.isEmpty {
                    emptyFilterState
                } else if viewModel.isLoupeMode {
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
        .onKeyPress(.leftArrow) {
            viewModel.selectPreviousPhoto()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            viewModel.selectNextPhoto()
            return .handled
        }
        .onKeyPress(.return) {
            if let url = viewModel.selectedItemURL {
                viewModel.openInDarkroom(url)
            }
            return .handled
        }
        .onKeyPress(characters: CharacterSet(charactersIn: "pPxXuUzZ012345")) { press in
            let ch = press.characters.lowercased()
            switch ch {
            case "p":
                viewModel.setFlag(.picked)
                return .handled
            case "x":
                viewModel.setFlag(.rejected)
                return .handled
            case "u":
                viewModel.setFlag(.unflagged)
                return .handled
            case "z":
                if viewModel.isLoupeMode {
                    viewModel.toggleOpticalLoupe()
                    return .handled
                }
            case "0", "1", "2", "3", "4", "5":
                if let val = Int(ch) {
                    viewModel.setRating(val)
                    return .handled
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

                // Grid / Light Table toggle
                DarkroomSegmentedControl(
                    selection: $viewModel.isLoupeMode,
                    options: [
                        DarkroomSegmentOption(value: false, title: settings.t(.gridView), icon: "square.grid.3x3"),
                        DarkroomSegmentOption(value: true, title: settings.t(.loupeView), icon: "sun.max")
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

                // Batch Print Picked button
                DarkroomPillButton(
                    "\(settings.t(.printPicked)) (\(counts.picked))",
                    icon: "printer.filled.and.paper",
                    style: .prominent,
                    isDisabled: counts.picked == 0,
                    compact: true
                ) {
                    viewModel.showBatchExportSheet = true
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(DarkroomTheme.panelBg)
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
        let thumb = viewModel.thumbnails[item.url]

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
        .onTapGesture(count: 2) {
            viewModel.openInLightTable(item.url)
        }
        .onTapGesture(count: 1) {
            viewModel.selectItem(item.url)
        }
        .contextMenu {
            Button(settings.t(.openInDarkroom)) { viewModel.openInDarkroom(item.url) }
            Divider()
            Button(settings.t(.pickAction)) { viewModel.setFlag(.picked, for: item.url) }
            Button(settings.t(.rejectAction)) { viewModel.setFlag(.rejected, for: item.url) }
            Button(settings.t(.unflagAction)) { viewModel.setFlag(.unflagged, for: item.url) }
        }
    }

    private func contactSheetCard(_ item: FilmFrame) -> some View {
        let isSelected = viewModel.selectedItemURL == item.url
        let isHovered = hoveredItemURL == item.url
        let thumb = viewModel.thumbnails[item.url]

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
        .onTapGesture(count: 2) {
            viewModel.openInLightTable(item.url)
        }
        .onTapGesture(count: 1) {
            viewModel.selectItem(item.url)
        }
        .contextMenu {
            Button(settings.t(.openInDarkroom)) { viewModel.openInDarkroom(item.url) }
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

                if let item = viewModel.selectedLibraryItem {
                    let displayImg = (viewModel.isLightTableShowDeveloped ? viewModel.developedLoupeImage : nil)
                        ?? viewModel.loupeImage
                        ?? viewModel.thumbnails[item.url]
                    if viewModel.isLightTableLit {
                        SingleSlideLightTableView(
                            item: item,
                            image: displayImg,
                            rollTitle: viewModel.activeRoll?.title ?? "DARKROOM",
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
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let item = viewModel.selectedLibraryItem {
                HStack(spacing: 10) {
                    Text("\(item.frameCode)  •  \(item.fileName)")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.paperIvory)

                    Spacer()

                    if item.hasEdits {
                        HStack(spacing: 4) {
                            if viewModel.isRenderingLoupeDeveloped {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                            DarkroomPillButton(
                                viewModel.isLightTableShowDeveloped ? settings.t(.lightTableShowDeveloped) : settings.t(.lightTableShowOriginal),
                                icon: viewModel.isLightTableShowDeveloped ? "wand.and.stars" : "eye",
                                style: .subtle,
                                isActive: viewModel.isLightTableShowDeveloped,
                                compact: true
                            ) {
                                viewModel.isLightTableShowDeveloped.toggle()
                            }
                        }
                    }

                    DarkroomPillButton(
                        nil,
                        icon: viewModel.isLightTableLit ? "sun.max.fill" : "sun.max",
                        style: .subtle,
                        isActive: viewModel.isLightTableLit,
                        compact: true
                    ) {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            viewModel.isLightTableLit.toggle()
                        }
                    }
                    .help(settings.t(.lightTableBacklightHint))

                    DarkroomPillButton(
                        viewModel.loupeMagnification.label,
                        icon: "scope",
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

                    DarkroomPillButton(
                        settings.t(.pickAction),
                        icon: "flag.fill",
                        style: .subtle,
                        isActive: item.flag == .picked,
                        compact: true
                    ) {
                        viewModel.setFlag(.picked, for: item.url)
                    }

                    DarkroomPillButton(
                        settings.t(.rejectAction),
                        icon: "xmark.circle",
                        style: item.flag == .rejected ? .destructive : .subtle,
                        compact: true
                    ) {
                        viewModel.setFlag(.rejected, for: item.url)
                    }

                    DarkroomPillButton(
                        settings.t(.openInDarkroom),
                        icon: "wand.and.stars",
                        style: .prominent,
                        compact: true
                    ) {
                        viewModel.openInDarkroom(item.url)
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
        HStack {
            Text(settings.t(.cullingShortcutsHint))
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

                if isLoupeActive, let pt = hoverPoint, imageRect.contains(pt) {
                    let mag = magnification.factor
                    let relX = pt.x - imageOrigin.x
                    let relY = pt.y - imageOrigin.y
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
                case .ended:
                    hoverPoint = nil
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
    let isLoupeActive: Bool
    let magnification: LoupeMagnification
    let navigationDirection: Int
    let transitionToken: Int

    @State private var transportOffset: CGFloat = 0

    private var frameNum: String {
        String(format: "%02d", item.frameNumber)
    }

    private var edgeInk: Color {
        Color(red: 0.90, green: 0.62, blue: 0.22).opacity(0.92)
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
                    transportOffset = CGFloat(navigationDirection) * 72
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.86)) {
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
                Text("DARKROOM SAFETY FILM")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .tracking(1.4)
                Spacer()
                Text(rollTitle.uppercased())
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
                Text(item.fileName)
                    .opacity(0.75)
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
                        Text("DARKROOM SAFETY FILM")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .tracking(1.4)
                        Spacer()
                        Text(rollTitle.uppercased())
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
                        Text(item.fileName)
                            .opacity(0.75)
                            .lineLimit(1)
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
