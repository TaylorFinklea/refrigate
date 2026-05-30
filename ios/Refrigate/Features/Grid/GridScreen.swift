import SwiftUI

struct GridScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService
    var onSelectCamera: (Camera) -> Void = { _ in }

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        content
            .navigationTitle("Grid")
            .task { await viewModel.load() }
            .refreshable { await viewModel.load() }
    }

    @ViewBuilder
    private var content: some View {
        switch viewModel.state {
        case .idle, .loading:
            RefStateView(style: .loading(message: "Loading cameras..."))
        case .loaded(let cameras):
            if cameras.isEmpty {
                RefStateView(style: .empty(
                    title: "No Cameras",
                    message: "Your Frigate server isn't reporting any cameras.",
                    systemImage: "camera"
                ))
            } else {
                ScrollView {
                    LazyVGrid(columns: gridColumns, spacing: Spacing.refL) {
                        ForEach(cameras) { camera in
                            GridTile(camera: camera, service: thumbnails, onTap: onSelectCamera)
                        }
                    }
                    .padding(Spacing.refL)
                }
            }
        case .failed(let message):
            // CamerasViewModel already mapped the underlying FrigateError via
            // friendlyMessage(for:) so a server-unreachable failure reads as
            // "check your network and the server URL" rather than the
            // String(describing:) developer trace.
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }

    private var gridColumns: [GridItem] {
        let columnCount = horizontalSizeClass == .regular ? 3 : 2
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.refL), count: columnCount)
    }
}
