import SwiftUI
import DarkroomCore

struct RejectReviewSheet: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings
    @Environment(\.dismiss) private var dismiss

    @State private var showFinalConfirm = false

    private var rejected: [FilmFrame] {
        viewModel.rejectedItems
    }

    private var formattedSize: String {
        let bytes = viewModel.rejectedTotalBytes()
        let fmt = ByteCountFormatter()
        fmt.countStyle = .file
        return fmt.string(fromByteCount: bytes)
    }

    private let columns = [
        GridItem(.adaptive(minimum: 135, maximum: 170), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "trash.circle.fill")
                    .font(.title2)
                    .foregroundStyle(DarkroomTheme.safelightCrimson)

                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.t(.rejectReviewTitle))
                        .font(.title3.bold())
                        .foregroundStyle(DarkroomTheme.paperIvory)
                    Text("\(rejected.count) RAW · \(formattedSize)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                }
                Spacer()
            }

            // Reassurance banner
            HStack(spacing: 8) {
                Image(systemName: "shield.checkered")
                    .foregroundStyle(DarkroomTheme.pickEmerald)
                Text(settings.t(.rejectReviewNotice))
                    .font(.system(size: 11))
                    .foregroundStyle(DarkroomTheme.warmStone)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DarkroomTheme.cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(DarkroomTheme.hairline, lineWidth: 1))

            // Grid of rejected frames
            if rejected.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.circle")
                        .font(.system(size: 32))
                        .foregroundStyle(DarkroomTheme.pickEmerald)
                    Text(settings.t(.allRejectedRescued))
                        .font(.subheadline)
                        .foregroundStyle(DarkroomTheme.warmStone)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(rejected) { item in
                            rejectCard(item)
                        }
                    }
                    .padding(4)
                }
            }

            Divider().overlay(DarkroomTheme.hairline)

            // Footer buttons
            HStack {
                Button(settings.t(.cancel)) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(role: .destructive) {
                    showFinalConfirm = true
                } label: {
                    Label("\(settings.t(.moveToTrashAction)) (\(rejected.count))", systemImage: "trash")
                }
                .buttonStyle(.borderedProminent)
                .tint(DarkroomTheme.safelightCrimson)
                .disabled(rejected.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 640, height: 500)
        .background(DarkroomTheme.panelBg)
        .alert(settings.t(.confirmTrashTitle), isPresented: $showFinalConfirm) {
            Button(settings.t(.cancel), role: .cancel) {}
            Button("\(settings.t(.confirmTrashBtn)) (\(rejected.count))", role: .destructive) {
                viewModel.trashRejectedOriginals()
                dismiss()
            }
        } message: {
            Text("\(rejected.count) RAW (\(formattedSize))\n\(settings.t(.rejectReviewNotice))")
        }
    }

    private func rejectCard(_ item: FilmFrame) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumb = viewModel.displayThumbnail(for: item.url) {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } else {
                        DarkroomTheme.obsidianBg
                            .overlay(
                                Image(systemName: "photo")
                                    .foregroundStyle(DarkroomTheme.warmStone.opacity(0.4))
                            )
                    }
                }
                .frame(height: 100)
                .frame(maxWidth: .infinity)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 5))

                Button {
                    viewModel.rescueFromRejected(item.url)
                } label: {
                    Text(settings.t(.rescuePhoto))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(DarkroomTheme.pickEmerald.opacity(0.92), in: Capsule())
                        .foregroundStyle(DarkroomTheme.obsidianBg)
                }
                .buttonStyle(.plain)
                .padding(5)
            }

            Text(item.fileName)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(DarkroomTheme.warmStone)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(6)
        .background(DarkroomTheme.cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(DarkroomTheme.safelightCrimson.opacity(0.35), lineWidth: 1))
    }
}
