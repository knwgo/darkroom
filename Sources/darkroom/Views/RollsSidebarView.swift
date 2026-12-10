import SwiftUI
import AppKit
import DarkroomCore

struct RollsSidebarView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @State private var renamingRoll: FilmRoll?
    @State private var renameText: String = ""
    @State private var hoveredRollID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(settings.t(.activeRollsTitle))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DarkroomTheme.warmStone)
                    .tracking(0.4)
                Spacer()
                Menu {
                    Button(settings.t(.openFolder)) { viewModel.openFolderDialog() }
                    Button(settings.t(.openRAW)) { viewModel.openRAWFilesDialog() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .frame(width: 24, height: 24)
                        .background(DarkroomTheme.cardBg, in: RoundedRectangle(cornerRadius: 6))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(settings.t(.addRoll))
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(viewModel.rolls) { roll in
                        rollRow(roll)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
            }

            Rectangle()
                .fill(DarkroomTheme.hairline)
                .frame(height: 1)

            DarkroomPillButton(
                settings.t(.addRoll),
                icon: "folder.badge.plus",
                style: .subtle,
                compact: true
            ) {
                viewModel.openFolderDialog()
            }
            .frame(maxWidth: .infinity)
            .padding(10)
        }
        .frame(width: 220)
        .background(DarkroomTheme.panelBg)
        .alert(settings.t(.renameRoll), isPresented: Binding(
            get: { renamingRoll != nil },
            set: { if !$0 { renamingRoll = nil } }
        )) {
            TextField("", text: $renameText)
            Button(settings.t(.cancel), role: .cancel) {
                renamingRoll = nil
            }
            Button(settings.t(.ok)) {
                if let roll = renamingRoll {
                    viewModel.renameRoll(roll.id, to: renameText)
                }
                renamingRoll = nil
            }
        } message: {
            Text(settings.t(.renameRollPrompt))
        }
    }

    private func rollRow(_ roll: FilmRoll) -> some View {
        let isActive = viewModel.activeRollID == roll.id
        let isAvailable = roll.isAvailable
        let isHovered = hoveredRollID == roll.id
        let stats = viewModel.rollStats[roll.id]

        return Button {
            viewModel.selectRoll(roll.id)
        } label: {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(isActive ? DarkroomTheme.safelightAmber : Color.clear)
                    .frame(width: 3, height: 26)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: isAvailable ? "film.stack" : "exclamationmark.triangle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(
                                !isAvailable ? DarkroomTheme.safelightCrimson :
                                (isActive ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
                            )
                        Text(roll.title)
                            .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                            .foregroundStyle(isActive ? DarkroomTheme.paperIvory : DarkroomTheme.paperIvory.opacity(0.75))
                            .lineLimit(1)
                        Spacer()
                    }

                    if !isAvailable {
                        Text(settings.t(.rollOffline))
                            .font(.system(size: 10))
                            .foregroundStyle(DarkroomTheme.safelightCrimson)
                    } else if let s = stats {
                        HStack(spacing: 6) {
                            Text("\(s.total)")
                                .foregroundStyle(DarkroomTheme.warmStone)
                            if s.picked > 0 {
                                Text("· \(s.picked) \(settings.t(.filterPicked))")
                                    .foregroundStyle(DarkroomTheme.pickEmerald)
                            }
                            if s.rejected > 0 {
                                Text("· \(s.rejected) \(settings.t(.filterRejected))")
                                    .foregroundStyle(DarkroomTheme.safelightCrimson)
                            }
                        }
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                    } else {
                        Text(roll.folderURL.lastPathComponent)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(DarkroomTheme.warmStone.opacity(0.6))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.leading, 5)
            .padding(.trailing, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(
                        isActive
                            ? DarkroomTheme.elevatedBg
                            : (isHovered ? DarkroomTheme.hoverFill : Color.clear)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hoveredRollID = hovering ? roll.id : (hoveredRollID == roll.id ? nil : hoveredRollID)
        }
        .contextMenu {
            if isAvailable {
                Button(settings.t(.rescanRoll)) {
                    viewModel.rescanRoll(roll.id)
                }
                Button(settings.t(.showInFinder)) {
                    NSWorkspace.shared.activateFileViewerSelecting([roll.folderURL])
                }
            }
            Button(settings.t(.renameRoll)) {
                renameText = roll.title
                renamingRoll = roll
            }
            Divider()
            Button(settings.t(.finishRoll), role: .destructive) {
                viewModel.closeRoll(roll.id)
            }
        }
    }
}
