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

            Divider().overlay(DarkroomTheme.hairline)

            if viewModel.rolls.isEmpty && viewModel.libraryItems.isEmpty && viewModel.metadata == nil {
                emptyStateView
            } else if viewModel.workspaceMode == .contactSheet {
                ContactSheetView(viewModel: viewModel, settings: settings)
            } else {
                darkroomWorkspace
            }
        }
        .background(DarkroomTheme.obsidianBg)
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
            ExportSheetView(viewModel: viewModel, settings: settings, isBatchMode: false)
        }
        .sheet(isPresented: $viewModel.showBatchExportSheet) {
            ExportSheetView(viewModel: viewModel, settings: settings, isBatchMode: true)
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

    private static let appIconImage: NSImage? = {
        guard let url = Bundle.module.url(forResource: "AppIcon", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    // MARK: - Top Darkroom Chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            // Wordmark with darkroom film cassette icon
            HStack(spacing: 7) {
                if let icon = Self.appIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 22, height: 22)
                } else {
                    Circle()
                        .fill(DarkroomTheme.safelightAmber)
                        .frame(width: 8, height: 8)
                        .shadow(color: DarkroomTheme.safelightAmber.opacity(0.6), radius: 4)
                }
                Text("darkroom")
                    .font(.system(size: 16, weight: .semibold, design: .serif))
                    .foregroundStyle(DarkroomTheme.paperIvory)
            }

            if !viewModel.libraryItems.isEmpty {
                Divider()
                    .frame(height: 16)
                    .overlay(DarkroomTheme.hairline)

                // Central Workspace Mode Switcher
                HStack(spacing: 2) {
                    modeTab(
                        title: settings.t(.contactSheet),
                        icon: "square.grid.3x3",
                        active: viewModel.workspaceMode == .contactSheet
                    ) {
                        viewModel.workspaceMode = .contactSheet
                    }

                    modeTab(
                        title: settings.t(.darkroom),
                        icon: "wand.and.stars",
                        active: viewModel.workspaceMode == .darkroom
                    ) {
                        if viewModel.metadata == nil, let url = viewModel.selectedItemURL ?? viewModel.libraryItems.first?.url {
                            viewModel.openInDarkroom(url)
                        } else {
                            viewModel.workspaceMode = .darkroom
                        }
                    }
                }
                .padding(3)
                .background(DarkroomTheme.cardBg)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(DarkroomTheme.hairline, lineWidth: 1))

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
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(DarkroomTheme.cardBg.opacity(0.6), in: Capsule())
                        .overlay(Capsule().stroke(DarkroomTheme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help(settings.t(.contactSheet))
                }
            }

            Spacer()

            if viewModel.workspaceMode == .darkroom && viewModel.metadata != nil {
                Button {
                    viewModel.showBefore.toggle()
                } label: {
                    Label(viewModel.showBefore ? settings.t(.before) : settings.t(.after), systemImage: "eye")
                }
                .buttonStyle(.bordered)
                .tint(viewModel.showBefore ? DarkroomTheme.safelightAmber : .secondary)
                .controlSize(.small)

                Button {
                    viewModel.resetAll()
                } label: {
                    Label(settings.t(.reset), systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            if viewModel.workspaceMode == .darkroom && viewModel.metadata != nil {
                Button {
                    viewModel.showExportSheet = true
                } label: {
                    Label(settings.t(.printExport), systemImage: "photo.artframe")
                }
                .buttonStyle(.borderedProminent)
                .tint(DarkroomTheme.safelightAmber)
                .controlSize(.small)
            }

            Button {
                viewModel.showSettingsSheet = true
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(settings.t(.settings))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(DarkroomTheme.panelBg)
    }

    private func modeTab(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(active ? DarkroomTheme.elevatedBg : Color.clear)
                .foregroundStyle(active ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
                .clipShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Darkroom Workspace

    private var darkroomWorkspace: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ZStack {
                        DarkroomTheme.obsidianBg

                        MetalCanvasView(
                            texture: viewModel.displayTexture,
                            renderEngine: viewModel.renderEngine,
                            isLinearSource: viewModel.showBefore,
                            zoomScale: $viewModel.zoomScale,
                            panOffset: $viewModel.panOffset,
                            isInteractive: !viewModel.isCropping,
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

                        // Floating Darkroom Zoom HUD
                        if viewModel.metadata != nil && !viewModel.isCropping {
                            VStack {
                                Spacer()
                                HStack {
                                    zoomHUD
                                    Spacer()
                                }
                            }
                            .padding(14)
                        }

                        if viewModel.isLoading {
                            loadingOverlay
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    if settings.showFilmstrip && viewModel.libraryItems.count > 1 {
                        Divider().overlay(DarkroomTheme.hairline)
                        FilmstripView(viewModel: viewModel, settings: settings)
                    }
                }

                Divider().overlay(DarkroomTheme.hairline)

                InspectorView(viewModel: viewModel, settings: settings)
            }

            Divider().overlay(DarkroomTheme.hairline)

            // Bottom EXIF & Quick Culling Bar
            HStack(spacing: 12) {
                if let meta = viewModel.metadata {
                    Image(systemName: "camera.aperture")
                        .foregroundStyle(DarkroomTheme.warmStone)
                    Text(meta.summaryLine)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.warmStone)
                }

                Spacer()

                if let item = viewModel.selectedLibraryItem {
                    HStack(spacing: 6) {
                        Button {
                            viewModel.setFlag(item.flag == .picked ? .unflagged : .picked)
                        } label: {
                            Image(systemName: "flag.fill")
                                .foregroundStyle(item.flag == .picked ? DarkroomTheme.pickEmerald : DarkroomTheme.warmStone)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.setFlag(item.flag == .rejected ? .unflagged : .rejected)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(item.flag == .rejected ? DarkroomTheme.safelightCrimson : DarkroomTheme.warmStone)
                        }
                        .buttonStyle(.plain)

                        HStack(spacing: 2) {
                            ForEach(1...5, id: \.self) { star in
                                Image(systemName: star <= item.rating ? "star.fill" : "star")
                                    .font(.system(size: 10))
                                    .foregroundStyle(star <= item.rating ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone.opacity(0.45))
                                    .onTapGesture {
                                        viewModel.setRating(item.rating == star ? 0 : star)
                                    }
                            }
                        }
                    }
                }

                if let lut = viewModel.activeLUT {
                    Text("•  \(lut.title)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(DarkroomTheme.panelBg)
        }
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        ZStack {
            DarkroomTheme.obsidianBg

            VStack(spacing: 20) {
                if let icon = Self.appIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 96, height: 96)
                        .shadow(color: .black.opacity(0.6), radius: 12, y: 4)
                        .scaleEffect(isDropTargeted ? 1.05 : 1.0)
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

                Text(settings.t(.emptyTitle))
                    .font(.system(size: 24, weight: .semibold, design: .serif))
                    .foregroundStyle(DarkroomTheme.paperIvory)

                Text(settings.t(.emptySubtitle))
                    .font(.subheadline)
                    .foregroundStyle(DarkroomTheme.warmStone)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)

                HStack(spacing: 12) {
                    Button {
                        viewModel.openFolderDialog()
                    } label: {
                        Label(settings.t(.openFolderBtn), systemImage: "folder.badge.plus")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DarkroomTheme.safelightAmber)
                    .controlSize(.large)

                    Button {
                        viewModel.openRAWFilesDialog()
                    } label: {
                        Label(settings.t(.openSingleRAWBtn), systemImage: "photo")
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
            .padding(44)
            .background(DarkroomTheme.panelBg.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(
                        isDropTargeted ? DarkroomTheme.safelightAmber : DarkroomTheme.hairline,
                        style: StrokeStyle(lineWidth: 1.5, dash: [8, 6])
                    )
            )
        }
    }

    private var zoomHUD: some View {
        HStack(spacing: 4) {
            Button {
                viewModel.zoomOut()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.zoomScale <= 1.01)
            .help(settings.t(.zoomOut))

            Button {
                viewModel.toggleDetailZoom()
            } label: {
                Text(viewModel.zoomScale <= 1.01 ? settings.t(.zoomFit) : "\(Int((viewModel.zoomScale * 100).rounded()))%")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(viewModel.zoomScale > 1.01 ? DarkroomTheme.safelightAmber : DarkroomTheme.paperIvory)
                    .frame(minWidth: 44)
            }
            .buttonStyle(.plain)
            .help(settings.t(.zoomReset))

            Button {
                viewModel.zoomIn()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .disabled(viewModel.zoomScale >= 11.99)
            .help(settings.t(.zoomIn))

            if viewModel.isUpgradingFullRes {
                ProgressView()
                    .controlSize(.mini)
                    .padding(.trailing, 4)
            } else if viewModel.isFullResReady && (viewModel.fullResOutputTexture != nil || viewModel.showBefore) {
                Text("HQ")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.pickEmerald)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(DarkroomTheme.pickEmerald.opacity(0.16), in: Capsule())
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .foregroundStyle(DarkroomTheme.paperIvory)
        .background(DarkroomTheme.panelBg.opacity(0.85), in: Capsule())
        .overlay(Capsule().stroke(DarkroomTheme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
    }

    private var loadingOverlay: some View {
        ZStack {
            Color.black.opacity(0.6)
            VStack(spacing: 10) {
                ProgressView()
                    .controlSize(.large)
                    .tint(DarkroomTheme.safelightAmber)
                Text(settings.t(.decodingRAW))
                    .font(.subheadline)
                    .foregroundStyle(DarkroomTheme.paperIvory)
            }
            .padding(24)
            .background(DarkroomTheme.cardBg, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(DarkroomTheme.hairline, lineWidth: 1))
        }
    }
}
