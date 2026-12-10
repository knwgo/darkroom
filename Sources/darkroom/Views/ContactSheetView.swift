import SwiftUI
import DarkroomCore

struct ContactSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @FocusState private var isFocused: Bool
    @State private var hoveredItemURL: URL?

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
        .onKeyPress(characters: CharacterSet(charactersIn: "pPxXuU012345")) { press in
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

                // Grid / Loupe toggle
                DarkroomSegmentedControl(
                    selection: $viewModel.isLoupeMode,
                    options: [
                        DarkroomSegmentOption(value: false, title: settings.t(.gridView), icon: "square.grid.3x3"),
                        DarkroomSegmentOption(value: true, title: settings.t(.loupeView), icon: "magnifyingglass.circle")
                    ],
                    accentColor: DarkroomTheme.safelightAmber,
                    compact: true
                )
                .frame(width: 158)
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
        .shadow(color: isSelected ? DarkroomTheme.safelightAmber.opacity(0.14) : .black.opacity(0.28), radius: isSelected ? 8 : 4, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { hovering in
            hoveredItemURL = hovering ? item.url : (hoveredItemURL == item.url ? nil : hoveredItemURL)
        }
        .onTapGesture(count: 2) {
            viewModel.openInDarkroom(item.url)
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
                DarkroomTheme.obsidianBg

                if let item = viewModel.selectedLibraryItem {
                    let displayImg = viewModel.loupeImage ?? viewModel.thumbnails[item.url]
                    if let img = displayImg {
                        Image(nsImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .padding(24)
                            .opacity(item.flag == .rejected ? 0.45 : 1.0)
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
