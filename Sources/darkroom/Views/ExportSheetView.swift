import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DarkroomCore

struct ExportSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings
    let isBatchMode: Bool
    @Environment(\.dismiss) private var dismiss

    @State private var presetSelection: ExportResolutionOption = .webHD
    @State private var customLongEdge: Int = 1600
    @State private var colorSpace: OutputColorSpace = .sRGB
    @State private var quality: Double = 0.92
    @State private var preserveEXIF: Bool = true
    @State private var stripGPS: Bool = true
    @State private var oneOfOnePrint: Bool = false
    @State private var exportFolderPath: String = ""
    @State private var conflictPolicy: ExportConflictPolicy = .appendSuffix
    @State private var limitFileSize: Bool = false
    @State private var maxFileSizeMB: Double = 10.0
    @State private var enableCompanionExport: Bool = false
    @State private var companionResolution: ExportResolutionOption = .webHD
    @State private var companionLimitFileSize: Bool = true
    @State private var companionMaxFileSizeMB: Double = 5.0
    @State private var exportStatus: String?

    // Developing Bath Reveal state
    @State private var bathStageIndex: Int = 0
    @State private var isBathAnimating: Bool = false
    @State private var revealedURL: URL?
    @State private var revealedImage: NSImage?
    @State private var revealedRecipe: BlindDevelopRecipe?
    @State private var revealOpacity: Double = 0

    private var currentResolutionPreset: ResolutionPreset {
        presetSelection.toResolutionPreset(customLongEdge: customLongEdge)
    }

    private var previewDimensions: (width: Int, height: Int) {
        guard let meta = viewModel.metadata else { return (0, 0) }
        return RenderEngine.computeOutputDimensions(
            sourceWidth: meta.width,
            sourceHeight: meta.height,
            geometry: viewModel.params.geometry,
            targetMaxLongEdge: currentResolutionPreset.maxLongEdge
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let recipe = revealedRecipe, let url = revealedURL {
                revealCardView(recipe: recipe, url: url)
            } else {
                exportFormView
            }
        }
        .padding(20)
        .frame(width: revealedRecipe != nil ? 520 : 500)
        .background(DarkroomTheme.panelBg)
        .onAppear {
            presetSelection = settings.defaultResolutionPreset
            customLongEdge = settings.defaultCustomLongEdge
            colorSpace = settings.defaultExportColorSpace
            quality = settings.defaultJPEGQuality
            preserveEXIF = settings.defaultPreserveEXIF
            stripGPS = settings.defaultStripGPS
            oneOfOnePrint = settings.defaultOneOfOnePrint
            exportFolderPath = settings.defaultExportFolderPath
            conflictPolicy = settings.defaultConflictPolicy
            limitFileSize = settings.defaultLimitFileSize
            maxFileSizeMB = settings.defaultMaxFileSizeMB
            enableCompanionExport = settings.defaultEnableCompanionExport
            companionResolution = settings.defaultCompanionResolution
            companionLimitFileSize = settings.defaultCompanionLimitFileSize
            companionMaxFileSizeMB = settings.defaultCompanionMaxFileSizeMB
        }
    }

    // MARK: - Export Configuration Form

    private var exportFormView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: isBatchMode ? "printer.filled.and.paper" : "photo.artframe")
                    .font(.title2)
                    .foregroundStyle(DarkroomTheme.safelightAmber)
                Text(isBatchMode ? "\(settings.t(.printBatchTitle)) (\(viewModel.pickedItems.count))" : settings.t(.printOrderTitle))
                    .font(.title3.bold())
                    .foregroundStyle(DarkroomTheme.paperIvory)
                Spacer()
            }

            Divider().overlay(DarkroomTheme.hairline)

            Form {
                HStack {
                    Text(settings.t(.exportFolderLabel))
                    Spacer()
                    Text(exportFolderPath.isEmpty
                         ? settings.t(.askEveryTime)
                         : URL(fileURLWithPath: exportFolderPath).lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(DarkroomTheme.warmStone)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !exportFolderPath.isEmpty {
                        Button {
                            exportFolderPath = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(DarkroomTheme.warmStone)
                        }
                        .buttonStyle(.plain)
                    }
                    Button(settings.t(.chooseFolderBtn)) {
                        let panel = NSOpenPanel()
                        panel.canChooseDirectories = true
                        panel.canChooseFiles = false
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            exportFolderPath = url.path
                        }
                    }
                    .controlSize(.small)
                }

                Picker(settings.t(.conflictPolicyLabel), selection: $conflictPolicy) {
                    Text(settings.t(.conflictAppendSuffix)).tag(ExportConflictPolicy.appendSuffix)
                    Text(settings.t(.conflictOverwrite)).tag(ExportConflictPolicy.overwrite)
                }

                Picker(settings.t(.resolution), selection: $presetSelection) {
                    ForEach(ExportResolutionOption.allCases) { opt in
                        Text(settings.t(opt.l10nKey)).tag(opt)
                    }
                }

                if presetSelection == .custom {
                    HStack {
                        Text(settings.t(.customLongEdgeLabel))
                        Spacer()
                        TextField("", value: $customLongEdge, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                if !isBatchMode && viewModel.metadata != nil {
                    HStack {
                        Text(settings.t(.outputDimensions))
                        Spacer()
                        Text("\(previewDimensions.width) × \(previewDimensions.height) px")
                            .foregroundStyle(DarkroomTheme.warmStone)
                            .monospacedDigit()
                    }
                }

                Picker(settings.t(.colorSpace), selection: $colorSpace) {
                    ForEach(OutputColorSpace.allCases) { cs in
                        Text(cs.rawValue).tag(cs)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(settings.t(.jpegQuality))
                        Spacer()
                        Text("\(Int((quality * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(DarkroomTheme.safelightAmber)
                    }
                    Slider(value: $quality, in: 0.5...1.0)
                        .tint(DarkroomTheme.safelightAmber)
                }

                Toggle(settings.t(.limitFileSizeLabel), isOn: $limitFileSize)
                if limitFileSize {
                    HStack {
                        Text(settings.t(.maxFileSizeMBLabel))
                        Spacer()
                        TextField("", value: $maxFileSizeMB, format: .number)
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 80)
                            .textFieldStyle(.roundedBorder)
                    }
                }

                Section {
                    Toggle(settings.t(.companionExportToggle), isOn: $enableCompanionExport)
                    if enableCompanionExport {
                        Picker(settings.t(.companionResolutionLabel), selection: $companionResolution) {
                            ForEach(ExportResolutionOption.allCases.filter { $0 != .custom && $0 != .original }) { opt in
                                Text(settings.t(opt.l10nKey)).tag(opt)
                            }
                        }
                        Toggle(settings.t(.companionLimitSizeLabel), isOn: $companionLimitFileSize)
                        if companionLimitFileSize {
                            HStack {
                                Text(settings.t(.maxFileSizeMBLabel))
                                Spacer()
                                TextField("", value: $companionMaxFileSizeMB, format: .number)
                                    .labelsHidden()
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 80)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }
                }

                Toggle(settings.t(.preserveEXIF), isOn: $preserveEXIF)
                if preserveEXIF {
                    Toggle(settings.t(.stripGPS), isOn: $stripGPS)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: $oneOfOnePrint) {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles")
                                    .foregroundStyle(DarkroomTheme.safelightAmber)
                                Text(settings.t(.oneOfOneToggle))
                                    .fontWeight(.semibold)
                            }
                        }
                        .tint(DarkroomTheme.safelightAmber)

                        Text(settings.t(.oneOfOneSubtitle))
                            .font(.caption2)
                            .foregroundStyle(DarkroomTheme.warmStone)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 420, maxHeight: 560)

            if isBathAnimating {
                developingBathProgressView
            } else if viewModel.isExporting {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: viewModel.exportProgress)
                        .tint(DarkroomTheme.safelightAmber)
                    Text(settings.t(.exportingProgress))
                        .font(.caption)
                        .foregroundStyle(DarkroomTheme.warmStone)
                }
            } else if let status = exportStatus {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(DarkroomTheme.warmStone)
            }

            HStack {
                Spacer()
                Button(settings.t(.cancel)) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isBathAnimating)

                Button {
                    if isBatchMode {
                        startBatchExport()
                    } else {
                        startSingleExport()
                    }
                } label: {
                    Text(isBatchMode ? settings.t(.exportBatchAction) : settings.t(.exportAction))
                }
                .buttonStyle(.borderedProminent)
                .tint(DarkroomTheme.safelightAmber)
                .disabled(viewModel.isExporting || isBathAnimating || (isBatchMode ? viewModel.pickedItems.isEmpty : viewModel.metadata == nil))
            }
        }
    }

    // MARK: - Developing Bath Progress

    private var developingBathProgressView: some View {
        let stages = [
            settings.t(.bathDeveloping),
            settings.t(.bathStop),
            settings.t(.bathFixing)
        ]
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Circle()
                    .fill(DarkroomTheme.safelightAmber)
                    .frame(width: 7, height: 7)
                    .shadow(color: DarkroomTheme.safelightAmber.opacity(0.8), radius: 4)
                Text(stages[min(bathStageIndex, stages.count - 1)])
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.safelightAmber)
                Spacer()
            }
            ProgressView()
                .progressViewStyle(.linear)
                .tint(DarkroomTheme.safelightAmber)
        }
        .padding(10)
        .background(DarkroomTheme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(DarkroomTheme.safelightAmber.opacity(0.3), lineWidth: 1))
    }

    // MARK: - One-of-One Print Reveal Card

    private func revealCardView(recipe: BlindDevelopRecipe, url: URL) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Circle()
                    .fill(DarkroomTheme.safelightAmber)
                    .frame(width: 7, height: 7)
                Text(settings.t(.bathReady))
                    .font(.system(size: 13, weight: .bold, design: .serif))
                    .foregroundStyle(DarkroomTheme.paperIvory)
                Spacer()
                Text("\(settings.t(.editionStamp)) \(recipe.formattedEdition)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.safelightAmber)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(DarkroomTheme.safelightAmber.opacity(0.16), in: Capsule())
            }

            // Developing Tray Reveal
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(DarkroomTheme.obsidianBg)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(DarkroomTheme.hairline, lineWidth: 1))

                if let img = revealedImage {
                    Image(nsImage: img)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .padding(12)
                        .opacity(revealOpacity)
                }
            }
            .frame(height: 290)
            .onAppear {
                withAnimation(.easeOut(duration: 1.1)) {
                    revealOpacity = 1.0
                }
            }

            // Darkroom Provenance Slip
            VStack(alignment: .leading, spacing: 4) {
                Text("EDITION \(recipe.formattedEdition)  •  SEED \(recipe.formattedSeed)")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(DarkroomTheme.paperIvory)

                Text(recipe.summary(isChinese: settings.language == .zhHans))
                    .font(.system(size: 11))
                    .foregroundStyle(DarkroomTheme.warmStone)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DarkroomTheme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(DarkroomTheme.hairline, lineWidth: 1))

            HStack {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                } label: {
                    Label(settings.t(.showInFinder), systemImage: "folder")
                }
                .buttonStyle(.bordered)

                Spacer()

                Button(settings.t(.done)) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(DarkroomTheme.safelightAmber)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    // MARK: - Actions

    private func buildExportSpec() -> JPEGExportSpec {
        let compSuffix: String
        switch companionResolution {
        case .res4K: compSuffix = "_4k"
        case .webHD: compSuffix = "_2048px"
        case .compact: compSuffix = "_1200px"
        default: compSuffix = "_copy"
        }
        let comp: CompanionExportSpec? = enableCompanionExport
            ? CompanionExportSpec(
                resolutionPreset: companionResolution.toResolutionPreset(customLongEdge: 2048),
                maxFileSizeMB: companionLimitFileSize ? max(0.1, companionMaxFileSizeMB) : nil,
                suffix: compSuffix
            )
            : nil
        return JPEGExportSpec(
            resolutionPreset: currentResolutionPreset,
            colorSpace: colorSpace,
            quality: quality,
            preserveEXIF: preserveEXIF,
            stripGPS: stripGPS,
            oneOfOnePrint: oneOfOnePrint,
            conflictPolicy: conflictPolicy,
            maxFileSizeMB: limitFileSize ? max(0.1, maxFileSizeMB) : nil,
            companion: comp
        )
    }

    private func startSingleExport() {
        guard let meta = viewModel.metadata else { return }
        let baseName = meta.fileURL.deletingPathExtension().lastPathComponent
        let destURL: URL

        var isDir: ObjCBool = false
        if !exportFolderPath.isEmpty,
           FileManager.default.fileExists(atPath: exportFolderPath, isDirectory: &isDir),
           isDir.boolValue {
            destURL = URL(fileURLWithPath: exportFolderPath).appendingPathComponent("\(baseName)_darkroom.jpg")
        } else {
            let panel = NSSavePanel()
            panel.title = settings.t(.printOrderTitle)
            panel.allowedContentTypes = [.jpeg]
            panel.nameFieldStringValue = "\(baseName)_darkroom.jpg"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destURL = url
        }

        let spec = buildExportSpec()
        if oneOfOnePrint {
            isBathAnimating = true
            bathStageIndex = 0
            let startTime = Date()

            Task {
                try? await Task.sleep(nanoseconds: 450_000_000)
                bathStageIndex = 1
                try? await Task.sleep(nanoseconds: 450_000_000)
                bathStageIndex = 2
            }

            viewModel.exportJPEG(spec: spec, to: destURL) { result in
                Task { @MainActor in
                    let elapsed = Date().timeIntervalSince(startTime)
                    if elapsed < 1.35 {
                        try? await Task.sleep(nanoseconds: UInt64((1.35 - elapsed) * 1_000_000_000))
                    }
                    isBathAnimating = false
                    switch result {
                    case .success(let (url, recipe)):
                        if let recipe = recipe {
                            self.revealedURL = url
                            self.revealedImage = NSImage(contentsOf: url)
                            self.revealOpacity = 0
                            self.revealedRecipe = recipe
                        } else {
                            dismiss()
                        }
                    case .failure(let err):
                        exportStatus = err.localizedDescription
                    }
                }
            }
        } else {
            exportStatus = settings.t(.exportingProgress)
            viewModel.exportJPEG(spec: spec, to: destURL) { result in
                switch result {
                case .success:
                    dismiss()
                case .failure(let err):
                    exportStatus = err.localizedDescription
                }
            }
        }
    }

    private func startBatchExport() {
        let folderURL: URL
        var isDir: ObjCBool = false
        if !exportFolderPath.isEmpty,
           FileManager.default.fileExists(atPath: exportFolderPath, isDirectory: &isDir),
           isDir.boolValue {
            folderURL = URL(fileURLWithPath: exportFolderPath)
        } else {
            let panel = NSOpenPanel()
            panel.title = settings.t(.exportBatchAction)
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            folderURL = url
        }

        let spec = buildExportSpec()
        exportStatus = settings.t(.exportingProgress)
        viewModel.exportBatchPicked(spec: spec, toFolder: folderURL) { result in
            switch result {
            case .success:
                dismiss()
            case .failure(let err):
                exportStatus = err.localizedDescription
            }
        }
    }
}
