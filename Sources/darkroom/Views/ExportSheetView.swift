import SwiftUI
import AppKit
import UniformTypeIdentifiers
import DarkroomCore

struct ExportSheetView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    @State private var revealedProcess: FilmProcess = .colorNegative
    @State private var trayStartDate: Date?
    @State private var isTrayDeveloping: Bool = false
    @State private var trayRevealCompleted: Bool = false
    @State private var stampSettled: Bool = false
    @State private var trayTimelineTask: Task<Void, Never>?
    @State private var pendingStagingDir: URL?
    @State private var pendingStagedMasterURL: URL?
    @State private var pendingFinalDestURL: URL?
    @State private var pendingConflictPolicy: ExportConflictPolicy = .appendSuffix
    @State private var pendingRawURL: URL?
    @State private var isHoveringAbort: Bool = false

    private func trayDuration(for process: FilmProcess) -> Double {
        switch process {
        case .bwNegative: return 38.0
        case .colorNegative: return 42.0
        case .cinemaNegative: return 45.0
        case .slide: return 44.0
        case .instant: return 38.0
        }
    }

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

    private var revealWindowWidth: CGFloat {
        guard let img = revealedImage, img.size.height > 0 else { return 760 }
        let aspect = img.size.width / img.size.height
        if aspect < 0.88 { return 560 }
        if aspect <= 1.12 { return 620 }
        return 760
    }

    private var revealTrayHeight: CGFloat {
        guard let img = revealedImage, img.size.height > 0 else { return 490 }
        let aspect = img.size.width / img.size.height
        if aspect < 0.88 { return 580 }
        if aspect <= 1.12 { return 540 }
        return 490
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let recipe = revealedRecipe, let url = revealedURL {
                revealCardView(recipe: recipe, url: url)
            } else {
                exportFormView
            }
        }
        .padding(revealedRecipe != nil ? 24 : 20)
        .frame(width: revealedRecipe != nil ? revealWindowWidth : 500)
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
        .onDisappear {
            trayTimelineTask?.cancel()
            trayTimelineTask = nil
            cleanupPendingStaging(rollbackEdition: !trayRevealCompleted)
        }
        .interactiveDismissDisabled(isTrayDeveloping)
    }

    // MARK: - Export Configuration Form

    private var exportFormView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "photo.artframe")
                    .font(.title2)
                    .foregroundStyle(DarkroomTheme.safelightAmber)
                Text(settings.t(.printOrderTitle))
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

                if viewModel.metadata != nil {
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
                    startSingleExport()
                } label: {
                    Text(settings.t(.exportAction))
                }
                .buttonStyle(.borderedProminent)
                .tint(DarkroomTheme.safelightAmber)
                .disabled(viewModel.isExporting || isBathAnimating || viewModel.metadata == nil)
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

    // MARK: - One-of-One Print Reveal Card (4-Process Physical Metal Developing Tray)

    private struct TrayStageMeta {
        let stageIndex: Int
        let stageTitle: String
        let processBadge: String
        let indicatorColor: Color
        let slipOpacity: Double
    }

    private func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
        guard edge1 > edge0 else { return x >= edge1 ? 1.0 : 0.0 }
        let t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
        return t * t * (3.0 - 2.0 * t)
    }

    private func formatDarkroomTimer(_ seconds: Double) -> String {
        let clamped = max(0.0, seconds)
        let whole = Int(clamped)
        let tenths = Int((clamped - Double(whole)) * 10.0)
        let mins = whole / 60
        let secs = whole % 60
        return String(format: "%02d:%02d.%d", mins, secs, tenths)
    }

    private func processBadgeText(for process: FilmProcess) -> String {
        switch process {
        case .bwNegative: return settings.t(.processBadgeBW)
        case .colorNegative: return settings.t(.processBadgeC41)
        case .cinemaNegative: return settings.t(.processBadgeECN2)
        case .slide: return settings.t(.processBadgeE6)
        case .instant: return settings.t(.processBadgeInstant)
        }
    }

    private func computeStageMeta(process: FilmProcess, elapsed: Double, completed: Bool) -> TrayStageMeta {
        let badge = processBadgeText(for: process)
        let dur = trayDuration(for: process)
        if completed {
            return TrayStageMeta(
                stageIndex: 3,
                stageTitle: settings.t(.bathReady),
                processBadge: badge,
                indicatorColor: DarkroomTheme.safelightAmber,
                slipOpacity: 1.0
            )
        }

        let slipOpacity = smoothstep(dur - 4.0, dur - 0.8, elapsed)

        switch process {
        case .bwNegative:
            let stage: Int
            let title: String
            if elapsed >= 30.0 { stage = 3; title = settings.t(.bwPhase4) }
            else if elapsed >= 22.0 { stage = 2; title = settings.t(.bwPhase3) }
            else if elapsed >= 4.0 { stage = 1; title = settings.t(.bwPhase2) }
            else { stage = 0; title = settings.t(.bwPhase1) }
            return TrayStageMeta(
                stageIndex: stage,
                stageTitle: title,
                processBadge: badge,
                indicatorColor: elapsed >= 30.0 ? DarkroomTheme.safelightAmber : DarkroomTheme.safelightCrimson,
                slipOpacity: slipOpacity
            )

        case .colorNegative:
            let stage: Int
            let title: String
            if elapsed >= 34.0 { stage = 3; title = settings.t(.c41Phase4) }
            else if elapsed >= 21.5 { stage = 2; title = settings.t(.c41Phase3) }
            else if elapsed >= 4.0 { stage = 1; title = settings.t(.c41Phase2) }
            else { stage = 0; title = settings.t(.c41Phase1) }
            return TrayStageMeta(
                stageIndex: stage,
                stageTitle: title,
                processBadge: badge,
                indicatorColor: elapsed >= 34.0 ? DarkroomTheme.safelightAmber : Color(red: 0.84, green: 0.44, blue: 0.14),
                slipOpacity: slipOpacity
            )

        case .cinemaNegative:
            let stage: Int
            let title: String
            let indicator: Color
            if elapsed >= 37.0 {
                stage = 3
                title = settings.t(.ecn2Phase4)
                indicator = DarkroomTheme.safelightAmber
            } else if elapsed >= 24.5 {
                stage = 2
                title = settings.t(.ecn2Phase3)
                indicator = Color(red: 0.86, green: 0.48, blue: 0.18)
            } else if elapsed >= 11.0 {
                stage = 1
                title = settings.t(.ecn2Phase2)
                indicator = Color(red: 0.82, green: 0.44, blue: 0.16)
            } else {
                stage = 0
                title = settings.t(.ecn2Phase1)
                indicator = Color(red: 0.42, green: 0.68, blue: 0.74)
            }
            return TrayStageMeta(
                stageIndex: stage,
                stageTitle: title,
                processBadge: badge,
                indicatorColor: indicator,
                slipOpacity: slipOpacity
            )

        case .slide:
            let stage: Int
            let title: String
            if elapsed >= 34.0 { stage = 3; title = settings.t(.e6Phase4) }
            else if elapsed >= 15.5 { stage = 2; title = settings.t(.e6Phase3) }
            else if elapsed >= 11.4 { stage = 1; title = settings.t(.e6Phase2) }
            else { stage = 0; title = settings.t(.e6Phase1) }
            return TrayStageMeta(
                stageIndex: stage,
                stageTitle: title,
                processBadge: badge,
                indicatorColor: elapsed >= 34.0 ? Color(red: 0.96, green: 0.93, blue: 0.86) : DarkroomTheme.safelightAmber,
                slipOpacity: slipOpacity
            )

        case .instant:
            let stage: Int
            let title: String
            if elapsed >= 34.0 { stage = 3; title = settings.t(.instantPhase4) }
            else if elapsed >= 22.0 { stage = 2; title = settings.t(.instantPhase3) }
            else if elapsed >= 3.5 { stage = 1; title = settings.t(.instantPhase2) }
            else { stage = 0; title = settings.t(.instantPhase1) }
            return TrayStageMeta(
                stageIndex: stage,
                stageTitle: title,
                processBadge: badge,
                indicatorColor: DarkroomTheme.safelightAmber,
                slipOpacity: slipOpacity
            )
        }
    }

    private func startTrayReveal() {
        trayTimelineTask?.cancel()
        if !settings.enableDevelopingTrayAnimation || reduceMotion {
            trayStartDate = nil
            isTrayDeveloping = false
            trayRevealCompleted = true
            stampSettled = true
            DarkroomFeedback.shared.play(.editionStamp)
            return
        }

        let process = revealedProcess
        trayStartDate = Date()
        isTrayDeveloping = true
        trayRevealCompleted = false
        stampSettled = false

        switch process {
        case .bwNegative:
            // 38.0s B&W Silver Gelatin darkroom audio timeline
            DarkroomFeedback.shared.play(.trayDip)
            trayTimelineTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 11_000_000_000) // 11.0s: gentle agitation
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayAgitate)

                try? await Task.sleep(nanoseconds: 11_000_000_000) // 22.0s: transfer to Stop & Fix bath
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayDip)

                try? await Task.sleep(nanoseconds: 8_000_000_000)  // 30.0s: 5000K viewing lamp on
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.lightSwitch)

                try? await Task.sleep(nanoseconds: 6_500_000_000)  // 36.5s: Edition stamp lands
                guard !Task.isCancelled else { return }
                finishTrayReveal()
            }

        case .colorNegative:
            // 42.0s C-41 / RA-4 Color darkroom audio timeline
            DarkroomFeedback.shared.play(.trayDip)
            trayTimelineTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 12_000_000_000) // 12.0s: gentle color-bath agitation
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayAgitate)

                try? await Task.sleep(nanoseconds: 9_500_000_000)  // 21.5s: enter Bleach-Fix
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayDip)

                try? await Task.sleep(nanoseconds: 12_500_000_000) // 34.0s: 5000K viewing lamp on
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.lightSwitch)

                try? await Task.sleep(nanoseconds: 6_500_000_000)  // 40.5s: Edition stamp lands
                guard !Task.isCancelled else { return }
                finishTrayReveal()
            }

        case .cinemaNegative:
            // 45.0s ECN-2 Cinema darkroom audio timeline (Alkaline Remjet Pre-Bath -> CD-3 -> Bleach-Fix -> 5000K)
            DarkroomFeedback.shared.play(.trayDip)
            trayTimelineTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 5_500_000_000)  // 5.5s: pre-bath agitation washing off carbon Remjet
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayAgitate)

                try? await Task.sleep(nanoseconds: 5_500_000_000)  // 11.0s: transfer to CD-3 cinema color developer
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayDip)

                try? await Task.sleep(nanoseconds: 13_500_000_000) // 24.5s: enter Bleach-Fix
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayDip)

                try? await Task.sleep(nanoseconds: 12_500_000_000) // 37.0s: 5000K cinema inspection light on
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.lightSwitch)

                try? await Task.sleep(nanoseconds: 6_500_000_000)  // 43.5s: Edition stamp lands
                guard !Task.isCancelled else { return }
                finishTrayReveal()
            }

        case .slide:
            // 44.0s E-6 Slide Reversal audio timeline
            DarkroomFeedback.shared.play(.trayDip)
            trayTimelineTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 11_400_000_000) // 11.4s: Reversal Exposure flash
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.loupeClick)

                try? await Task.sleep(nanoseconds: 4_100_000_000)  // 15.5s: E-6 color developer bath
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.trayAgitate)

                try? await Task.sleep(nanoseconds: 18_500_000_000) // 34.0s: 5000K Light Table backlight on
                guard !Task.isCancelled else { return }
                DarkroomFeedback.shared.play(.lightSwitch)

                try? await Task.sleep(nanoseconds: 8_500_000_000)  // 42.5s: Edition stamp lands
                guard !Task.isCancelled else { return }
                finishTrayReveal()
            }

        case .instant:
            // 38.0s Instant Diffusion audio timeline (roller eject -> quiet self-development -> stamp)
            DarkroomFeedback.shared.play(.filmAdvance)
            trayTimelineTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 36_500_000_000) // 36.5s: Edition stamp lands
                guard !Task.isCancelled else { return }
                finishTrayReveal()
            }
        }
    }

    private func cleanupPendingStaging(rollbackEdition: Bool) {
        if let dir = pendingStagingDir {
            try? FileManager.default.removeItem(at: dir)
            pendingStagingDir = nil
        }
        pendingStagedMasterURL = nil
        pendingFinalDestURL = nil
        pendingRawURL = nil
        if rollbackEdition, let recipe = revealedRecipe {
            settings.rollbackPrintEditionNumber(ifCurrentEquals: recipe.editionNumber)
        }
    }

    private func commitStagedPrintIfNeeded() {
        guard let stagingDir = pendingStagingDir,
              let stagedMaster = pendingStagedMasterURL,
              let finalDest = pendingFinalDestURL else {
            return
        }

        let fm = FileManager.default
        let destDir = finalDest.deletingLastPathComponent()
        let finalMasterURL = JPEGExporter.resolveDestinationURL(finalDest, policy: pendingConflictPolicy)

        do {
            try fm.createDirectory(at: destDir, withIntermediateDirectories: true)

            // Move master print first
            if fm.fileExists(atPath: finalMasterURL.path) {
                try fm.removeItem(at: finalMasterURL)
            }
            try fm.moveItem(at: stagedMaster, to: finalMasterURL)

            // Move any companion export files (e.g. *_2048px.jpg) written into stagingDir
            if let remaining = try? fm.contentsOfDirectory(at: stagingDir, includingPropertiesForKeys: nil) {
                let stagedStem = stagedMaster.deletingPathExtension().lastPathComponent
                let finalStem = finalMasterURL.deletingPathExtension().lastPathComponent
                for item in remaining where item.lastPathComponent != stagedMaster.lastPathComponent {
                    let origName = item.lastPathComponent
                    let targetName: String
                    if origName.hasPrefix(stagedStem) {
                        targetName = finalStem + String(origName.dropFirst(stagedStem.count))
                    } else {
                        targetName = origName
                    }
                    let compTarget = JPEGExporter.resolveDestinationURL(
                        destDir.appendingPathComponent(targetName),
                        policy: pendingConflictPolicy
                    )
                    if fm.fileExists(atPath: compTarget.path) {
                        try? fm.removeItem(at: compTarget)
                    }
                    try? fm.moveItem(at: item, to: compTarget)
                }
            }

            try? fm.removeItem(at: stagingDir)
            self.revealedURL = finalMasterURL
            if let rawURL = pendingRawURL {
                viewModel.markPhotoPrinted(rawURL)
            }
        } catch {
            exportStatus = error.localizedDescription
        }

        pendingStagingDir = nil
        pendingStagedMasterURL = nil
        pendingFinalDestURL = nil
        pendingRawURL = nil
    }

    private func abortTrayDevelop() {
        trayTimelineTask?.cancel()
        trayTimelineTask = nil
        isTrayDeveloping = false
        cleanupPendingStaging(rollbackEdition: true)
        dismiss()
    }

    private func finishTrayReveal() {
        guard !trayRevealCompleted else { return }
        trayTimelineTask?.cancel()
        trayTimelineTask = nil
        commitStagedPrintIfNeeded()
        isTrayDeveloping = false
        DarkroomFeedback.shared.play(.editionStamp)
        withAnimation(.spring(response: 0.42, dampingFraction: 0.78)) {
            trayRevealCompleted = true
            stampSettled = true
        }
    }

    private func revealCardView(recipe: BlindDevelopRecipe, url: URL) -> some View {
        let process = revealedProcess
        let totalDur = trayDuration(for: process)

        return TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isTrayDeveloping)) { context in
            let elapsed: Double = {
                if trayRevealCompleted { return totalDur }
                guard let start = trayStartDate else { return 0 }
                return max(0, min(totalDur, context.date.timeIntervalSince(start)))
            }()

            let meta = computeStageMeta(process: process, elapsed: elapsed, completed: trayRevealCompleted)
            let pulse = 0.62 + 0.38 * sin(elapsed * 2.4)

            VStack(alignment: .leading, spacing: 16) {
                // Darkroom Enlarger Timer Header
                HStack(spacing: 12) {
                    // Physical recessed safelight indicator jewel
                    ZStack {
                        Circle()
                            .fill(DarkroomTheme.obsidianBg)
                            .frame(width: 16, height: 16)
                            .overlay(Circle().stroke(DarkroomTheme.hairline, lineWidth: 1))
                        Circle()
                            .fill(meta.indicatorColor)
                            .frame(width: 7.5, height: 7.5)
                            .opacity(trayRevealCompleted ? 1.0 : pulse)
                            .shadow(color: meta.indicatorColor.opacity(0.9), radius: trayRevealCompleted ? 3 : 6)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(meta.stageTitle)
                            .font(.system(size: 14.5, weight: .bold, design: .serif))
                            .foregroundStyle(DarkroomTheme.paperIvory)
                            .contentTransition(.opacity)

                        HStack(spacing: 8) {
                            Text(meta.processBadge)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(DarkroomTheme.warmStone.opacity(0.85))
                                .tracking(1.0)

                            HStack(spacing: 4.5) {
                                ForEach(0..<4, id: \.self) { idx in
                                    Capsule()
                                        .fill(
                                            idx < meta.stageIndex || trayRevealCompleted
                                                ? DarkroomTheme.safelightAmber.opacity(0.85)
                                                : (idx == meta.stageIndex
                                                   ? meta.indicatorColor
                                                   : DarkroomTheme.warmStone.opacity(0.22))
                                        )
                                        .frame(width: idx == meta.stageIndex && !trayRevealCompleted ? 12 : 5, height: 4)
                                        .animation(.easeInOut(duration: 0.35), value: meta.stageIndex)
                                }
                            }
                        }
                    }

                    Spacer()

                    if stampSettled {
                        HStack(spacing: 6) {
                            Image(systemName: "seal.fill")
                                .font(.system(size: 10))
                            Text("\(settings.t(.editionStamp)) \(recipe.formattedEdition)")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .tracking(0.6)
                        }
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(DarkroomTheme.safelightAmber.opacity(0.14), in: Capsule())
                        .overlay(
                            Capsule().stroke(DarkroomTheme.safelightAmber.opacity(0.42), lineWidth: 1)
                        )
                        .transition(.scale(scale: 1.22).combined(with: .opacity))
                    } else {
                        // Recessed darkroom LED timer readout (GraLab / Ilford style)
                        Text(formatDarkroomTimer(elapsed))
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .tracking(1.2)
                            .foregroundStyle(meta.indicatorColor)
                            .shadow(color: meta.indicatorColor.opacity(0.55), radius: 5)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color(red: 0.045, green: 0.042, blue: 0.042))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6)
                                            .stroke(Color.white.opacity(0.08), lineWidth: 1)
                                    )
                            )
                    }
                }

                // Real-time Metal Physical Optical-Density Developing Tray
                ZStack {
                    if let img = revealedImage {
                        DevelopingTrayMetalView(
                            image: img,
                            process: process,
                            elapsed: elapsed,
                            duration: totalDur,
                            seed: recipe.seed,
                            isCompleted: trayRevealCompleted
                        )
                    } else {
                        DarkroomTheme.obsidianBg
                    }
                }
                .frame(height: revealTrayHeight)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(trayRevealCompleted ? 0.14 : 0.09),
                                    Color.black.opacity(0.55)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: Color.black.opacity(0.45), radius: 14, y: 6)
                .onAppear {
                    startTrayReveal()
                }

                if trayRevealCompleted {
                    // Darkroom Provenance Slip (only revealed once print is fixed and committed)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("EDITION \(recipe.formattedEdition)  •  SEED \(recipe.formattedSeed)")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(DarkroomTheme.paperIvory)

                        Text(recipe.summary(isChinese: settings.language == .zhHans))
                            .font(.system(size: 11.5))
                            .foregroundStyle(DarkroomTheme.warmStone)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(DarkroomTheme.cardBg)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(DarkroomTheme.hairline, lineWidth: 1))
                    .transition(.opacity.combined(with: .move(edge: .bottom)))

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
                    .transition(.opacity)
                } else {
                    // Immersive darkroom footer: hide export actions; keep a whisper-quiet abort control (Esc)
                    HStack {
                        Spacer()
                        Button {
                            abortTrayDevelop()
                        } label: {
                            Text(settings.t(.abortPrint))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(
                                    DarkroomTheme.warmStone.opacity(isHoveringAbort ? 0.85 : 0.38)
                                )
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            isHoveringAbort = hovering
                        }
                        .keyboardShortcut(.cancelAction)
                    }
                    .padding(.top, -4)
                }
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
            let useStagingForTray = settings.enableDevelopingTrayAnimation && !reduceMotion
            let exportTargetURL: URL
            var createdStagingDir: URL? = nil

            if useStagingForTray {
                let stageDir = FileManager.default.temporaryDirectory
                    .appendingPathComponent("darkroom-tray-\(UUID().uuidString)", isDirectory: true)
                try? FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
                createdStagingDir = stageDir
                exportTargetURL = stageDir.appendingPathComponent(destURL.lastPathComponent)
            } else {
                exportTargetURL = destURL
            }

            isBathAnimating = true
            bathStageIndex = 0
            let startTime = Date()

            Task {
                try? await Task.sleep(nanoseconds: 280_000_000)
                bathStageIndex = 1
                try? await Task.sleep(nanoseconds: 280_000_000)
                bathStageIndex = 2
            }

            viewModel.exportJPEG(spec: spec, to: exportTargetURL, deferMarkPrinted: useStagingForTray) { result in
                Task { @MainActor in
                    let elapsed = Date().timeIntervalSince(startTime)
                    if elapsed < 0.35 {
                        try? await Task.sleep(nanoseconds: UInt64((0.35 - elapsed) * 1_000_000_000))
                    }
                    isBathAnimating = false
                    switch result {
                    case .success(let (writtenURL, recipe)):
                        if let recipe = recipe {
                            self.revealedProcess = CuratedFilmCatalog.stock(for: viewModel.params.filmLUT.selectedPresetID)?.process ?? .colorNegative
                            if useStagingForTray, let stageDir = createdStagingDir {
                                self.pendingStagingDir = stageDir
                                self.pendingStagedMasterURL = writtenURL
                                self.pendingFinalDestURL = destURL
                                self.pendingConflictPolicy = spec.conflictPolicy
                                self.pendingRawURL = meta.fileURL
                            }
                            self.revealedURL = writtenURL
                            self.revealedImage = NSImage(contentsOf: writtenURL)
                            self.trayRevealCompleted = false
                            self.stampSettled = false
                            self.revealedRecipe = recipe
                        } else {
                            if let stageDir = createdStagingDir {
                                try? FileManager.default.removeItem(at: stageDir)
                            }
                            dismiss()
                        }
                    case .failure(let err):
                        if let stageDir = createdStagingDir {
                            try? FileManager.default.removeItem(at: stageDir)
                        }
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
}
