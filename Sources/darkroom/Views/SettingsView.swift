import SwiftUI
import DarkroomCore

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var viewModel: EditorViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var cacheClearedNotice = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "gearshape.2.fill")
                    .font(.title3)
                    .foregroundStyle(DarkroomTheme.safelightAmber)
                Text(settings.t(.settingsTitle))
                    .font(.title3.bold())
                    .foregroundStyle(DarkroomTheme.paperIvory)
                Spacer()
            }

            Divider().overlay(DarkroomTheme.hairline)

            Form {
                Section {
                    Picker(settings.t(.languageLabel), selection: $settings.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.displayName).tag(lang)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(settings.t(.appearanceSection)) {
                    Toggle(settings.t(.showFilmstripLabel), isOn: $settings.showFilmstrip)
                }

                Section(settings.t(.feedbackSection)) {
                    Toggle(settings.t(.enableSoundEffectsLabel), isOn: $settings.enableSoundEffects)
                        .onChange(of: settings.enableSoundEffects) { _, enabled in
                            if enabled {
                                DarkroomFeedback.shared.play(.lightSwitch)
                            }
                        }
                    Toggle(settings.t(.enableHapticsLabel), isOn: $settings.enableHaptics)
                        .onChange(of: settings.enableHaptics) { _, enabled in
                            if enabled {
                                DarkroomFeedback.shared.play(.loupeClick)
                            }
                        }
                }

                Section(settings.t(.grainPhysicsSection)) {
                    Toggle(settings.t(.physicsNPS), isOn: $settings.enableMultiLayerNPS)
                    Toggle(settings.t(.physicsCrowded), isOn: $settings.enableCrowdedEmulsions)
                    Toggle(settings.t(.physicsMTF), isOn: $settings.enableEmulsionMTF)
                    Toggle(settings.t(.physicsPush), isOn: $settings.enableExposureCoupling)
                }

                Section(settings.t(.exportDefaultsSection)) {
                    HStack {
                        Text(settings.t(.defaultExportFolderLabel))
                        Spacer()
                        Text(settings.defaultExportFolderPath.isEmpty
                             ? settings.t(.askEveryTime)
                             : URL(fileURLWithPath: settings.defaultExportFolderPath).lastPathComponent)
                            .font(.caption)
                            .foregroundStyle(DarkroomTheme.warmStone)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if !settings.defaultExportFolderPath.isEmpty {
                            Button {
                                settings.defaultExportFolderPath = ""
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
                                settings.defaultExportFolderPath = url.path
                            }
                        }
                        .controlSize(.small)
                    }

                    Picker(settings.t(.conflictPolicyLabel), selection: $settings.defaultConflictPolicy) {
                        Text(settings.t(.conflictAppendSuffix)).tag(ExportConflictPolicy.appendSuffix)
                        Text(settings.t(.conflictOverwrite)).tag(ExportConflictPolicy.overwrite)
                    }

                    Picker(settings.t(.defaultResolutionLabel), selection: $settings.defaultResolutionPreset) {
                        ForEach(ExportResolutionOption.allCases) { opt in
                            Text(settings.t(opt.l10nKey)).tag(opt)
                        }
                    }

                    if settings.defaultResolutionPreset == .custom {
                        HStack {
                            Text(settings.t(.customLongEdgeLabel))
                            Spacer()
                            TextField("", value: $settings.defaultCustomLongEdge, format: .number)
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    Picker(settings.t(.defaultColorSpaceLabel), selection: $settings.defaultExportColorSpace) {
                        ForEach(OutputColorSpace.allCases) { cs in
                            Text(cs.rawValue).tag(cs)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(settings.t(.defaultQualityLabel))
                            Spacer()
                            Text("\(Int((settings.defaultJPEGQuality * 100).rounded()))%")
                                .monospacedDigit()
                                .foregroundStyle(DarkroomTheme.safelightAmber)
                        }
                        Slider(value: $settings.defaultJPEGQuality, in: 0.5...1.0)
                            .tint(DarkroomTheme.safelightAmber)
                    }

                    Toggle(settings.t(.limitFileSizeLabel), isOn: $settings.defaultLimitFileSize)
                    if settings.defaultLimitFileSize {
                        HStack {
                            Text(settings.t(.maxFileSizeMBLabel))
                            Spacer()
                            TextField("", value: $settings.defaultMaxFileSizeMB, format: .number)
                                .labelsHidden()
                                .multilineTextAlignment(.trailing)
                                .frame(width: 80)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    Toggle(settings.t(.companionExportToggle), isOn: $settings.defaultEnableCompanionExport)
                    if settings.defaultEnableCompanionExport {
                        Picker(settings.t(.companionResolutionLabel), selection: $settings.defaultCompanionResolution) {
                            ForEach(ExportResolutionOption.allCases.filter { $0 != .custom && $0 != .original }) { opt in
                                Text(settings.t(opt.l10nKey)).tag(opt)
                            }
                        }
                        Toggle(settings.t(.companionLimitSizeLabel), isOn: $settings.defaultCompanionLimitFileSize)
                        if settings.defaultCompanionLimitFileSize {
                            HStack {
                                Text(settings.t(.maxFileSizeMBLabel))
                                Spacer()
                                TextField("", value: $settings.defaultCompanionMaxFileSizeMB, format: .number)
                                    .labelsHidden()
                                    .multilineTextAlignment(.trailing)
                                    .frame(width: 80)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                    }

                    Toggle(settings.t(.preserveEXIF), isOn: $settings.defaultPreserveEXIF)
                    if settings.defaultPreserveEXIF {
                        Toggle(settings.t(.stripGPS), isOn: $settings.defaultStripGPS)
                    }

                    Toggle(settings.t(.defaultOneOfOneLabel), isOn: $settings.defaultOneOfOnePrint)
                    Toggle(settings.t(.enableDevelopingTrayAnimationLabel), isOn: $settings.enableDevelopingTrayAnimation)
                        .padding(.leading, 16)
                }

                Section(settings.t(.catalogSection)) {
                    HStack {
                        Button(role: .destructive) {
                            viewModel.clearCatalogCache()
                            cacheClearedNotice = true
                        } label: {
                            Text(settings.t(.clearCatalogCache))
                        }

                        if cacheClearedNotice {
                            Spacer()
                            Text(settings.t(.cacheClearedMsg))
                                .font(.caption)
                                .foregroundStyle(DarkroomTheme.pickEmerald)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)

            HStack {
                Spacer()
                Button(settings.t(.done)) {
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(DarkroomTheme.safelightAmber)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 680)
        .background(DarkroomTheme.panelBg)
        .onChange(of: settings.grainPhysics) { _, _ in
            viewModel.reprocess()
        }
    }
}
