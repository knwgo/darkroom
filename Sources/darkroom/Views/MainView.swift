import SwiftUI
import UniformTypeIdentifiers
import DarkroomCore

struct MainView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings
    @State private var isDropTargeted = false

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
                if newMode == .darkroom,
                   let url = viewModel.selectedItemURL ?? viewModel.libraryItems.first?.url,
                   viewModel.metadata?.fileURL != url {
                    viewModel.openInDarkroom(url)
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
        .background(DarkroomTheme.panelBg)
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
                                    straightenDegrees: viewModel.params.geometry.straightenDegrees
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

                    if settings.showFilmstrip && viewModel.libraryItems.count > 1 {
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

    // MARK: - Empty State (Minimal Gallery)

    private var emptyStateView: some View {
        ZStack {
            DarkroomTheme.obsidianBg

            // Soft safelight ambient glow
            RadialGradient(
                colors: [
                    DarkroomTheme.safelightAmber.opacity(isDropTargeted ? 0.14 : 0.06),
                    DarkroomTheme.obsidianBg.opacity(0)
                ],
                center: .center,
                startRadius: 20,
                endRadius: 340
            )
            .animation(.easeOut(duration: 0.2), value: isDropTargeted)

            VStack(spacing: 18) {
                if let icon = Self.appIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 92, height: 92)
                        .shadow(color: .black.opacity(0.65), radius: 18, y: 8)
                        .scaleEffect(isDropTargeted ? 1.06 : 1.0)
                        .animation(.easeOut(duration: 0.18), value: isDropTargeted)
                } else {
                    ZStack {
                        Circle()
                            .fill(DarkroomTheme.safelightAmber.opacity(0.12))
                            .frame(width: 84, height: 84)
                        Image(systemName: "film.stack")
                            .font(.system(size: 36))
                            .foregroundStyle(isDropTargeted ? DarkroomTheme.safelightAmber : DarkroomTheme.paperIvory)
                    }
                }

                VStack(spacing: 8) {
                    Text(settings.t(.emptyTitle))
                        .font(.system(size: 25, weight: .semibold, design: .serif))
                        .foregroundStyle(DarkroomTheme.paperIvory)

                    Text(settings.t(.emptySubtitle))
                        .font(.system(size: 13))
                        .foregroundStyle(DarkroomTheme.warmStone)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                }

                HStack(spacing: 10) {
                    DarkroomPillButton(
                        settings.t(.openFolderBtn),
                        icon: "folder.badge.plus",
                        style: .prominent
                    ) {
                        viewModel.openFolderDialog()
                    }

                    DarkroomPillButton(
                        settings.t(.openSingleRAWBtn),
                        icon: "photo",
                        style: .subtle
                    ) {
                        viewModel.openRAWFilesDialog()
                    }
                }
                .padding(.top, 6)
            }
            .padding(48)
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(DarkroomTheme.safelightAmber.opacity(0.55), lineWidth: 1.5)
                        .padding(24)
                }
            }
        }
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
