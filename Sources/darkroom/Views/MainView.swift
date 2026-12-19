import SwiftUI
import UniformTypeIdentifiers
import DarkroomCore

struct MainView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDropTargeted = false
    @State private var welcomeEntered = false

    var body: some View {
        VStack(spacing: 0) {
            topBar

            Rectangle()
                .fill(DarkroomTheme.hairline)
                .frame(height: 1)

            if viewModel.rolls.isEmpty && viewModel.libraryItems.isEmpty && viewModel.metadata == nil {
                emptyStateView
            } else if viewModel.workspaceMode == .contactSheet {
                ContactSheetView(viewModel: viewModel, settings: settings)
            } else {
                darkroomWorkspace
            }
        }
        .background(DarkroomTheme.obsidianBg)
        .ignoresSafeArea(.container, edges: .top)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            let group = DispatchGroup()
            var urls: [URL] = []
            let lock = NSLock()

            for provider in providers {
                group.enter()
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url = url {
                        lock.lock()
                        urls.append(url)
                        lock.unlock()
                    }
                    group.leave()
                }
            }

            group.notify(queue: .main) {
                viewModel.handleDroppedURLs(urls)
            }
            return true
        }
        .sheet(isPresented: $viewModel.showExportSheet) {
            ExportSheetView(viewModel: viewModel, settings: settings)
        }
        .sheet(isPresented: $viewModel.showSettingsSheet) {
            SettingsView(settings: settings, viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.showRejectReviewSheet) {
            RejectReviewSheet(viewModel: viewModel, settings: settings)
        }
        .alert(settings.t(.notice), isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button(settings.t(.ok), role: .cancel) {
                viewModel.errorMessage = nil
            }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .frame(minWidth: 1080, minHeight: 720)
    }

    private static let appIconImage: NSImage? = AppResources.appIconImage()

    // MARK: - Unified Titlebar & Darkroom Chrome

    private var workspaceModeBinding: Binding<WorkspaceMode> {
        Binding(
            get: { viewModel.workspaceMode },
            set: { newMode in
                if newMode == .darkroom {
                    viewModel.enterDarkroom()
                } else {
                    viewModel.workspaceMode = newMode
                }
            }
        )
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            // Wordmark with darkroom film cassette icon (inset past traffic lights)
            HStack(spacing: 7) {
                if let icon = Self.appIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 20, height: 20)
                } else {
                    Circle()
                        .fill(DarkroomTheme.safelightAmber)
                        .frame(width: 8, height: 8)
                }
                Text("darkroom")
                    .font(.system(size: 14.5, weight: .semibold, design: .serif))
                    .foregroundStyle(DarkroomTheme.paperIvory)
            }

            if !viewModel.libraryItems.isEmpty {
                Rectangle()
                    .fill(DarkroomTheme.hairline)
                    .frame(width: 1, height: 14)

                DarkroomSegmentedControl(
                    selection: workspaceModeBinding,
                    options: [
                        DarkroomSegmentOption(value: WorkspaceMode.contactSheet, title: settings.t(.contactSheet), icon: "light.panel"),
                        DarkroomSegmentOption(value: WorkspaceMode.darkroom, title: settings.t(.darkroom), icon: "camera.filters")
                    ],
                    accentColor: DarkroomTheme.safelightAmber,
                    compact: true
                )
                .frame(width: 196)

                if viewModel.workspaceMode == .darkroom, let roll = viewModel.activeRoll {
                    Button {
                        viewModel.workspaceMode = .contactSheet
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 10))
                            Text(roll.title)
                                .font(.system(size: 11, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(DarkroomTheme.warmStone)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(DarkroomTheme.cardBg.opacity(0.8), in: Capsule())
                        .overlay(Capsule().stroke(Color.white.opacity(0.05), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .help(settings.t(.contactSheet))
                }
            }

            Spacer()

            if viewModel.workspaceMode == .darkroom && viewModel.metadata != nil {
                DarkroomPillButton(
                    viewModel.showBefore ? settings.t(.before) : settings.t(.after),
                    icon: "eye",
                    style: .subtle,
                    isActive: viewModel.showBefore,
                    compact: true
                ) {
                    viewModel.showBefore.toggle()
                }

                DarkroomPillButton(
                    settings.t(.reset),
                    icon: "arrow.counterclockwise",
                    style: .ghost,
                    compact: true
                ) {
                    viewModel.resetAll()
                }

                DarkroomPillButton(
                    settings.t(.printExport),
                    icon: "photo.artframe",
                    style: .prominent,
                    compact: true
                ) {
                    viewModel.showExportSheet = true
                }
            }

            DarkroomPillButton(
                nil,
                icon: "gearshape",
                style: .ghost,
                compact: true
            ) {
                viewModel.showSettingsSheet = true
            }
            .help(settings.t(.settings))
        }
        .padding(.leading, 78)
        .padding(.trailing, 14)
        .frame(height: 38)
        .background(
            ZStack {
                DarkroomTheme.panelBg
                WindowTitlebarInteractionView()
            }
        )
    }

    // MARK: - Darkroom Workspace

    private var darkroomWorkspace: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ZStack {
                        DarkroomTheme.obsidianBg

                        ZStack {
                            MetalCanvasView(
                                texture: viewModel.displayTexture,
                                renderEngine: viewModel.renderEngine,
                                isLinearSource: viewModel.isDisplayingLinearFallback,
                                zoomScale: $viewModel.zoomScale,
                                panOffset: $viewModel.panOffset,
                                isInteractive: !viewModel.isCropping,
                                isLoupeActive: viewModel.isOpticalLoupeActive,
                                loupeMagnification: viewModel.loupeMagnification,
                                onLoupeMagnificationStep: { up in
                                    viewModel.stepLoupeMagnification(up: up)
                                },
                                onNavigatePhoto: { next in
                                    if next {
                                        viewModel.selectNextPhoto()
                                    } else {
                                        viewModel.selectPreviousPhoto()
                                    }
                                },
                                onNavigateStock: { next in
                                    if next {
                                        viewModel.selectNextStock()
                                    } else {
                                        viewModel.selectPreviousStock()
                                    }
                                },
                                renderVersion: viewModel.renderVersion
                            )

                            if viewModel.isCropping, let proxy = viewModel.proxyTexture {
                                CropOverlayView(
                                    cropRect: $viewModel.draftCrop,
                                    aspectRatio: viewModel.params.geometry.aspectRatio,
                                    rotationSteps90: viewModel.params.geometry.rotationSteps90,
                                    sourceWidth: proxy.width,
                                    sourceHeight: proxy.height,
                                    isStraightening: viewModel.isStraightening,
                                    straightenDegrees: viewModel.params.geometry.straightenDegrees,
                                    onCommit: { viewModel.commitCrop() },
                                    onCancel: { viewModel.cancelCrop() }
                                )
                            } else if viewModel.isStraightening, let tex = viewModel.displayTexture {
                                StraightenGridOverlay(
                                    textureWidth: tex.width,
                                    textureHeight: tex.height,
                                    degrees: viewModel.params.geometry.straightenDegrees
                                )
                            }
                        }
                        .padding(12)

                        if viewModel.isLoading {
                            loadingOverlay
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if settings.showFilmstrip && viewModel.darkroomItems.count > 1 {
                        Rectangle().fill(DarkroomTheme.hairline).frame(height: 1)
                        FilmstripView(viewModel: viewModel, settings: settings)
                    }
                }

                Rectangle().fill(DarkroomTheme.hairline).frame(width: 1)

                InspectorView(viewModel: viewModel, settings: settings)
            }

            Rectangle().fill(DarkroomTheme.hairline).frame(height: 1)

            // Bottom EXIF & Quick Culling Bar
            HStack(spacing: 12) {
                if let meta = viewModel.metadata {
                    HStack(spacing: 6) {
                        Image(systemName: "camera.aperture")
                            .font(.system(size: 10.5))
                            .foregroundStyle(DarkroomTheme.warmStone.opacity(0.8))
                        Text(meta.summaryLine)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(DarkroomTheme.warmStone)
                    }
                }

                Spacer()

                if let item = viewModel.selectedLibraryItem {
                    HStack(spacing: 8) {
                        Button {
                            viewModel.setFlag(item.flag == .picked ? .unflagged : .picked)
                        } label: {
                            Image(systemName: "flag.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.flag == .picked ? DarkroomTheme.pickEmerald : DarkroomTheme.warmStone.opacity(0.65))
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.setFlag(item.flag == .rejected ? .unflagged : .rejected)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(item.flag == .rejected ? DarkroomTheme.safelightCrimson : DarkroomTheme.warmStone.opacity(0.65))
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 2.5) {
                            ForEach(1...5, id: \.self) { star in
                                Image(systemName: star <= item.rating ? "star.fill" : "star")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(star <= item.rating ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(0.38))
                                    .onTapGesture {
                                        viewModel.setRating(item.rating == star ? 0 : star)
                                    }
                            }
                        }
                    }
                }

                if let lut = viewModel.activeLUT {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(DarkroomTheme.safelightAmber)
                            .frame(width: 4, height: 4)
                        Text(lut.title)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(DarkroomTheme.safelightAmber)
                    }
                }

                if viewModel.metadata != nil {
                    Rectangle()
                        .fill(DarkroomTheme.hairline)
                        .frame(width: 1, height: 12)

                    inlineZoomControls
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(DarkroomTheme.panelBg)
        }
        .focusable()
        .focusEffectDisabled()
        .onKeyPress(.leftArrow) {
            guard !viewModel.isCropping else { return .ignored }
            viewModel.selectPreviousPhoto()
            return .handled
        }
        .onKeyPress(.rightArrow) {
            guard !viewModel.isCropping else { return .ignored }
            viewModel.selectNextPhoto()
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard !viewModel.isCropping else { return .ignored }
            viewModel.selectPreviousStock()
            return .handled
        }
        .onKeyPress(.downArrow) {
            guard !viewModel.isCropping else { return .ignored }
            viewModel.selectNextStock()
            return .handled
        }
    }

    // MARK: - Empty State (Apple-Style Full-Bleed Darkroom Stage)

    private var emptyStateView: some View {
        ZStack {
            // Pure obsidian studio backdrop (no boxy container)
            LinearGradient(
                colors: [
                    Color(red: 0.045, green: 0.044, blue: 0.046),
                    Color(red: 0.028, green: 0.028, blue: 0.030),
                    Color(red: 0.022, green: 0.022, blue: 0.024)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // Broad, cinema-grade safelight ambient falloff
            RadialGradient(
                colors: [
                    DarkroomTheme.safelightAmber.opacity(isDropTargeted ? 0.16 : 0.068),
                    Color(red: 0.58, green: 0.18, blue: 0.08).opacity(isDropTargeted ? 0.07 : 0.024),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.40),
                startRadius: 20,
                endRadius: 560
            )
            .animation(.easeOut(duration: 0.35), value: isDropTargeted)
            .allowsHitTesting(false)

            // Whisper-quiet optical viewfinder corner ticks
            viewfinderCornerTicks
                .padding(34)
                .allowsHitTesting(false)

            // Subtle drop-active perimeter glow
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(DarkroomTheme.safelightAmber.opacity(0.45), lineWidth: 1.5)
                    .padding(20)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                Spacer(minLength: 40)

                VStack(spacing: 28) {
                    // Animated Darkroom Safelight Logo Emblem
                    darkroomAnimatedEmblem

                    // Apple-style metallic gradient display typography
                    VStack(spacing: 14) {
                        Text(isDropTargeted ? settings.t(.emptyDropActiveTitle) : settings.t(.emptyTitle))
                            .font(.system(size: 38, weight: .semibold, design: .default))
                            .tracking(-0.6)
                            .foregroundStyle(
                                isDropTargeted
                                    ? LinearGradient(
                                        colors: [
                                            Color(red: 1.0, green: 0.86, blue: 0.62),
                                            DarkroomTheme.safelightAmber
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                    : LinearGradient(
                                        colors: [
                                            Color(red: 0.99, green: 0.98, blue: 0.96),
                                            Color(red: 0.78, green: 0.75, blue: 0.71)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                            )
                            .multilineTextAlignment(.center)
                            .contentTransition(.opacity)

                        Text(settings.t(.emptySubtitle))
                            .font(.system(size: 15, weight: .regular))
                            .foregroundStyle(Color(red: 0.62, green: 0.60, blue: 0.58))
                            .multilineTextAlignment(.center)
                            .lineSpacing(3)
                            .frame(maxWidth: 460)
                    }

                    // Apple-style refined hero pill CTAs
                    HStack(spacing: 14) {
                        WelcomeHeroButton(
                            title: settings.t(.openFolderBtn),
                            icon: "folder.badge.plus",
                            isPrimary: true
                        ) {
                            DarkroomFeedback.shared.play(.loupeClick)
                            viewModel.openFolderDialog()
                        }

                        WelcomeHeroButton(
                            title: settings.t(.openSingleRAWBtn),
                            icon: "photo",
                            isPrimary: false
                        ) {
                            DarkroomFeedback.shared.play(.loupeClick)
                            viewModel.openRAWFilesDialog()
                        }
                    }
                    .padding(.top, 6)
                }
                .opacity(welcomeEntered ? 1.0 : 0.0)
                .offset(y: welcomeEntered ? 0 : 10)
                .animation(.easeOut(duration: 0.55), value: welcomeEntered)

                Spacer(minLength: 40)

                Text("DARKROOM LAB")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .tracking(3.0)
                    .foregroundStyle(DarkroomTheme.warmStone.opacity(0.28))
                    .padding(.bottom, 20)
            }
            .padding(.horizontal, 40)
        }
        .onAppear {
            welcomeEntered = true
        }
    }

    private var darkroomAnimatedEmblem: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0.0 : context.date.timeIntervalSinceReferenceDate
            // Ultra-subtle 8.5s tungsten safelight breathing — felt more than seen
            let breath = 0.5 + 0.5 * sin(t * (2.0 * .pi / 8.5))
            let glowOpacity: Double = isDropTargeted ? 0.24 : (0.085 + 0.045 * breath)

            ZStack {
                // Single soft, diffused ambient safelight glow behind the emblem (no rings, no sweeps)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                DarkroomTheme.safelightAmber.opacity(glowOpacity),
                                DarkroomTheme.safelightAmber.opacity(glowOpacity * 0.25),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: 92
                        )
                    )
                    .frame(width: 184, height: 184)

                if let icon = Self.appIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 92, height: 92)
                        .shadow(
                            color: DarkroomTheme.safelightAmber.opacity(isDropTargeted ? 0.22 : (0.06 + 0.04 * breath)),
                            radius: 26,
                            y: 2
                        )
                        .shadow(color: .black.opacity(0.75), radius: 22, y: 12)
                        .scaleEffect(isDropTargeted ? 1.05 : 1.0)
                        .animation(.spring(response: 0.30, dampingFraction: 0.75), value: isDropTargeted)
                } else {
                    Image(systemName: "film.stack")
                        .font(.system(size: 40))
                        .foregroundStyle(isDropTargeted ? DarkroomTheme.safelightAmber : DarkroomTheme.paperIvory)
                }
            }
            .frame(width: 140, height: 128)
        }
    }

    private var viewfinderCornerTicks: some View {
        let tickLen: CGFloat = 16
        let strokeColor = isDropTargeted
            ? DarkroomTheme.safelightAmber.opacity(0.32)
            : Color.white.opacity(0.08)
        return VStack {
            HStack {
                cornerTick(flipX: false, flipY: false, length: tickLen, color: strokeColor)
                Spacer()
                cornerTick(flipX: true, flipY: false, length: tickLen, color: strokeColor)
            }
            Spacer()
            HStack {
                cornerTick(flipX: false, flipY: true, length: tickLen, color: strokeColor)
                Spacer()
                cornerTick(flipX: true, flipY: true, length: tickLen, color: strokeColor)
            }
        }
    }

    private func cornerTick(flipX: Bool, flipY: Bool, length: CGFloat, color: Color) -> some View {
        Path { p in
            p.move(to: CGPoint(x: 0, y: length))
            p.addLine(to: CGPoint(x: 0, y: 0))
            p.addLine(to: CGPoint(x: length, y: 0))
        }
        .stroke(color, lineWidth: 1)
        .frame(width: length, height: length)
        .scaleEffect(x: flipX ? -1 : 1, y: flipY ? -1 : 1)
    }

    private var inlineZoomControls: some View {
        HStack(spacing: 6) {
            if !viewModel.isCropping {
                HStack(spacing: 2) {
                    Button {
                        viewModel.toggleOpticalLoupe()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 10, weight: .semibold))
                            Text(viewModel.loupeMagnification.label)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        }
                        .foregroundStyle(viewModel.isOpticalLoupeActive ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            viewModel.isOpticalLoupeActive ? DarkroomTheme.safelightAmber.opacity(0.14) : Color.clear,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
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
            }

            if viewModel.zoomScale > 1.01 {
                Button {
                    viewModel.resetZoom()
                } label: {
                    Text("\(Int((viewModel.zoomScale * 100).rounded()))%")
                        .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(DarkroomTheme.safelightAmber.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .help(settings.t(.zoomReset))
            }

            if viewModel.isUpgradingFullRes {
                ProgressView()
                    .controlSize(.mini)
            } else if viewModel.isFullResReady && (viewModel.fullResOutputTexture != nil || viewModel.showBefore) {
                Text("HQ")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.pickEmerald)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(DarkroomTheme.pickEmerald.opacity(0.15), in: Capsule())
            }
        }
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.55)
            VStack(spacing: 10) {
                ProgressView()
                    .controlSize(.large)
                    .tint(DarkroomTheme.safelightAmber)
                Text(settings.t(.decodingRAW))
                    .font(.subheadline)
                    .foregroundStyle(DarkroomTheme.paperIvory)
            }
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
            .background(DarkroomTheme.cardBg.opacity(0.7), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.08), lineWidth: 0.75))
        }
    }
}

// MARK: - Native macOS Titlebar Drag & Double-Click Zoom/Minimize

private struct WindowTitlebarInteractionView: NSViewRepresentable {
    func makeNSView(context: Context) -> TitlebarHitView {
        TitlebarHitView()
    }

    func updateNSView(_ nsView: TitlebarHitView, context: Context) {}

    final class TitlebarHitView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window = self.window else { return }
            if window.toolbar == nil {
                let toolbar = NSToolbar(identifier: "darkroom.unifiedCompactToolbar")
                toolbar.showsBaselineSeparator = false
                window.toolbar = toolbar
                window.toolbarStyle = .unifiedCompact
                window.titleVisibility = .hidden
                window.titlebarAppearsTransparent = true
            }
        }

        override func mouseDown(with event: NSEvent) {
            guard let window = self.window else {
                super.mouseDown(with: event)
                return
            }
            if event.clickCount == 2 {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                switch action {
                case "Minimize":
                    window.performMiniaturize(nil)
                case "None":
                    break
                default:
                    window.performZoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }
}

// MARK: - Apple-Style Refined Hero Pill CTA

private struct WelcomeHeroButton: View {
    let title: String
    let icon: String
    let isPrimary: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(title)
                    .font(.system(size: 13.5, weight: .medium))
            }
            .foregroundStyle(isPrimary ? Color(red: 0.08, green: 0.06, blue: 0.04) : DarkroomTheme.paperIvory.opacity(isHovered ? 1.0 : 0.90))
            .padding(.horizontal, 22)
            .frame(height: 40)
            .background {
                if isPrimary {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.96, green: 0.69, blue: 0.36).opacity(isHovered ? 1.0 : 0.95),
                                    DarkroomTheme.safelightAmber.opacity(isHovered ? 1.0 : 0.92)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .shadow(color: DarkroomTheme.safelightAmber.opacity(isHovered ? 0.32 : 0.18), radius: 14, y: 4)
                } else {
                    Capsule()
                        .fill(Color.white.opacity(isHovered ? 0.11 : 0.06))
                }
            }
            .overlay(
                Capsule()
                    .stroke(
                        isPrimary
                            ? Color.white.opacity(0.28)
                            : Color.white.opacity(isHovered ? 0.24 : 0.14),
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}
