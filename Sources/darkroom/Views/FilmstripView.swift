import SwiftUI
import DarkroomCore

struct FilmstripView: View {
    @ObservedObject var viewModel: EditorViewModel
    @ObservedObject var settings: AppSettings

    private var displayedItems: [FilmFrame] {
        viewModel.workspaceMode == .darkroom ? viewModel.darkroomItems : viewModel.filteredItems
    }

    var body: some View {
        VStack(spacing: 0) {
            FilmSprocketStrip(holeWidth: 8, holeHeight: 4.5, spacing: 11)
                .padding(.horizontal, 10)
                .padding(.top, 4)

            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 8) {
                        ForEach(displayedItems) { item in
                            filmFrame(item)
                                .id(item.url)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .animation(.easeInOut(duration: 0.2), value: displayedItems.map(\.url))
                }
                .onChange(of: viewModel.selectedItemURL) { _, newURL in
                    if let url = newURL {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            proxy.scrollTo(url, anchor: .center)
                        }
                    }
                }
            }

            FilmSprocketStrip(holeWidth: 8, holeHeight: 4.5, spacing: 11)
                .padding(.horizontal, 10)
                .padding(.bottom, 4)
        }
        .frame(height: 104)
        .background(DarkroomTheme.panelBg)
    }

    private func filmFrame(_ item: FilmFrame) -> some View {
        let isSelected = viewModel.selectedItemURL == item.url
        let thumb = viewModel.displayThumbnail(for: item.url)

        return VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                Rectangle()
                    .fill(Color.black)
                    .frame(width: 84, height: 56)
                    .overlay {
                        if let img = thumb {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 84, height: 56)
                                .clipped()
                                .opacity(item.flag == .rejected ? 0.35 : 1.0)
                        } else {
                            ProgressView()
                                .controlSize(.mini)
                        }
                    }

                HStack(spacing: 2) {
                    if item.isPrinted {
                        Circle()
                            .fill(DarkroomTheme.pickEmerald)
                            .frame(width: 5, height: 5)
                    } else if item.hasEdits {
                        Circle()
                            .fill(DarkroomTheme.safelightAmber)
                            .frame(width: 5, height: 5)
                    }
                    if item.flag == .picked {
                        Image(systemName: "flag.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(DarkroomTheme.pickEmerald)
                    } else if item.flag == .rejected {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(DarkroomTheme.safelightCrimson)
                    }
                }
                .padding(3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(
                RoundedRectangle(cornerRadius: 4)
                    .stroke(
                        isSelected ? DarkroomTheme.safelightAmber : Color.white.opacity(0.08),
                        lineWidth: isSelected ? 1.75 : 0.75
                    )
            )
            .shadow(color: isSelected ? DarkroomTheme.safelightAmber.opacity(0.22) : .clear, radius: 4)

            HStack(spacing: 4) {
                Text(item.frameCode)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(isSelected ? DarkroomTheme.safelightAmber : DarkroomTheme.warmStone)

                if item.rating > 0 {
                    Text("\(item.rating)★")
                        .font(.system(size: 8, design: .monospaced))
                        .foregroundStyle(DarkroomTheme.safelightAmber)
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if viewModel.workspaceMode == .darkroom {
                viewModel.openInDarkroom(item.url)
            } else {
                viewModel.selectItem(item.url)
            }
        }
    }
}
