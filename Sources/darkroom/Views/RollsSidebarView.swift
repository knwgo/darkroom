import SwiftUI
import AppKit
import DarkroomCore

struct RollsSidebarView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    @State private var renamingRoll: FilmRoll?
    @State private var renameText: String = ""

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text(settings.t(.activeRollsTitle))
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(DarkroomTheme.paperIvory)
                Spacer()
                Menu {
                    Button(settings.t(.openFolder)) { viewModel.openFolderDialog() }
                    Button(settings.t(.openRAW)) { viewModel.openRAWFilesDialog() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                        .frame(width: 22, height: 22)
                        .background(DarkroomTheme.cardBg, in: RoundedRectangle(cornerRadius: 5))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(settings.t(.addRoll))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider().overlay(DarkroomTheme.hairline)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(viewModel.rolls) { roll in
                        rollRow(roll)
                    }
                }
                .padding(8)
            }

            Divider().overlay(DarkroomTheme.hairline)

            Button {
                viewModel.openFolderDialog()
            } label: {
                Label(settings.t(.addRoll), systemImage: "folder.badge.plus")
                    .font(.system(size: 11, weight: .medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(10)
        }
        .frame(width: 215)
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
        let stats = viewModel.rollStats[roll.id]

        return Button {
            viewModel.selectRoll(roll.id)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: isAvailable ? "film.stack" : "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(
                            !isAvailable ? DarkroomTheme.safelightCrimson :
                            (isActive ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)
                        )
                    Text(roll.title)
                        .font(.system(size: 12, weight: isActive ? .semibold : .medium))
                        .foregroundStyle(isActive ? DarkroomTheme.paperIvory : DarkroomTheme.warmStone)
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
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isActive ? DarkroomTheme.elevatedBg : DarkroomTheme.cardBg.opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(isActive ? DarkroomTheme.safelightAmber.opacity(0.75) : DarkroomTheme.hairline, lineWidth: isActive ? 1.2 : 1)
            )
        }
        .buttonStyle(.plain)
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
