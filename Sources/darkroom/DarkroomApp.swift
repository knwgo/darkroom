import SwiftUI
import AppKit

enum AppResources {
    static let bundle: Bundle? = {
        let bundleName = "darkroom_darkroom.bundle"
        let candidates: [URL?] = [
            Bundle.main.resourceURL?.appendingPathComponent(bundleName),
            Bundle.main.bundleURL.appendingPathComponent(bundleName),
            Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(bundleName)
        ]
        for case let url? in candidates {
            if let b = Bundle(url: url) {
                return b
            }
        }
        return Bundle.module
    }()

    static func appIconImage() -> NSImage? {
        if let url = bundle?.url(forResource: "AppIcon", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return nil
    }
}

final class DarkroomAppDelegate: NSObject, NSApplicationDelegate {
    private func applyDockIcon() {
        if let iconImage = AppResources.appIconImage() {
            NSApplication.shared.applicationIconImage = iconImage
            NSApplication.shared.dockTile.display()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        applyDockIcon()
        NSApplication.shared.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            self.applyDockIcon()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct DarkroomApp: App {
    @NSApplicationDelegateAdaptor(DarkroomAppDelegate.self) var appDelegate
    @StateObject private var settings: AppSettings
    @StateObject private var viewModel: EditorViewModel

    init() {
        let appSettings = AppSettings()
        _settings = StateObject(wrappedValue: appSettings)
        _viewModel = StateObject(wrappedValue: EditorViewModel(settings: appSettings))
    }

    var body: some Scene {
        WindowGroup("darkroom") {
            MainView(viewModel: viewModel, settings: settings)
                .preferredColorScheme(.dark)
                .onAppear {
                    let args = CommandLine.arguments.dropFirst()
                    if let path = args.first(where: { !$0.hasPrefix("-") }) {
                        viewModel.handleCLIArgument(path: path)
                    } else {
                        viewModel.restoreLastSessionIfNeeded()
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(settings.t(.openRAW)) {
                    viewModel.openRAWFilesDialog()
                }
                .keyboardShortcut("o", modifiers: .command)

                Button(settings.t(.openFolder)) {
                    viewModel.openFolderDialog()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button(settings.t(.printExport)) {
                    viewModel.showExportSheet = true
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(viewModel.metadata == nil)
            }

            CommandGroup(replacing: .appSettings) {
                Button(settings.t(.settings)) {
                    viewModel.showSettingsSheet = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }

            CommandMenu(settings.t(.menuWorkspace)) {
                Button(settings.t(.contactSheet)) {
                    viewModel.workspaceMode = .contactSheet
                }
                .keyboardShortcut("1", modifiers: .command)
                .disabled(viewModel.libraryItems.isEmpty)

                Button(settings.t(.darkroom)) {
                    if let url = viewModel.selectedItemURL ?? viewModel.libraryItems.first?.url,
                       viewModel.metadata?.fileURL != url {
                        viewModel.openInDarkroom(url)
                    } else {
                        viewModel.workspaceMode = .darkroom
                    }
                }
                .keyboardShortcut("2", modifiers: .command)
                .disabled(viewModel.libraryItems.isEmpty)
            }

            CommandMenu(settings.t(.menuDarkroom)) {
                Button(settings.t(.reset)) {
                    viewModel.resetAll()
                }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(viewModel.metadata == nil)

                Button("\(settings.t(.before)) / \(settings.t(.after))") {
                    viewModel.showBefore.toggle()
                }
                .keyboardShortcut("\\", modifiers: [])
                .disabled(viewModel.metadata == nil)

                Divider()

                Button(settings.t(.zoomIn)) {
                    viewModel.zoomIn()
                }
                .keyboardShortcut("=", modifiers: .command)
                .disabled(viewModel.metadata == nil)

                Button(settings.t(.zoomOut)) {
                    viewModel.zoomOut()
                }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(viewModel.metadata == nil)

                Button(settings.t(.zoomReset)) {
                    viewModel.resetZoom()
                }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(viewModel.metadata == nil)

                Button(settings.t(.toggleLoupeZoom)) {
                    viewModel.toggleOpticalLoupe()
                }
                .keyboardShortcut("z", modifiers: [])
                .disabled(viewModel.metadata == nil && !(viewModel.workspaceMode == .contactSheet && viewModel.isLoupeMode))

                Divider()

                Button(settings.t(.pickAction)) {
                    viewModel.setFlag(.picked)
                }
                .keyboardShortcut("p", modifiers: [])
                .disabled(viewModel.selectedItemURL == nil)

                Button(settings.t(.rejectAction)) {
                    viewModel.setFlag(.rejected)
                }
                .keyboardShortcut("x", modifiers: [])
                .disabled(viewModel.selectedItemURL == nil)

                Button(settings.t(.unflagAction)) {
                    viewModel.setFlag(.unflagged)
                }
                .keyboardShortcut("u", modifiers: [])
                .disabled(viewModel.selectedItemURL == nil)
            }
        }
    }
}
