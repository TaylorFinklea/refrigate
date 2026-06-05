import SwiftUI

@MainActor
@Observable
final class CamerasViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded([Camera])
        case failed(String)
    }

    var state: State = .idle
    private let interceptor: ReloginInterceptor

    init(interceptor: ReloginInterceptor) {
        self.interceptor = interceptor
    }

    func load() async {
        state = .loading
        do {
            let cameras = try await interceptor.execute { client in
                try await client.cameras()
            }
            state = .loaded(cameras)
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }
}

/// Translates a thrown FrigateError into copy users can act on. Mirrors the
/// pattern in ConnectionViewModel so two screens producing the "we couldn't
/// reach Frigate" outcome don't say it two different ways.
func friendlyMessage(for error: Error) -> String {
    if let frigate = error as? FrigateError {
        switch frigate {
        case .invalidURL: return "Invalid server URL — fix it in Settings."
        case .transport: return "Couldn't reach Frigate. Check your network and the server URL in Settings."
        case .http(let status, _): return "Frigate returned HTTP \(status)."
        case .unauthorized: return "Frigate rejected the saved credentials. Update them in Settings."
        case .notFound: return "Frigate didn't recognize the request."
        case .decoding: return "Frigate returned an unexpected response."
        }
    }
    return error.localizedDescription
}

struct CamerasScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService

    @AppStorage("cameraBrowserLayout") private var layoutRawValue = CameraBrowserLayout.list.rawValue
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        content
            .navigationTitle("Cameras")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    layoutPicker
                }
            }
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
                cameraBrowser(cameras)
            }
        case .failed(let message):
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }

    @ViewBuilder
    private func cameraBrowser(_ cameras: [Camera]) -> some View {
        if layout.isGrid {
            ScrollView {
                LazyVGrid(columns: gridColumns(for: layout), spacing: Spacing.refL) {
                    ForEach(cameras) { camera in
                        GridTile(camera: camera, service: thumbnails)
                    }
                }
                .padding(Spacing.refL)
            }
        } else {
            List {
                ForEach(cameras) { camera in
                    CamerasListRow(camera: camera, service: thumbnails)
                }
            }
        }
    }

    private var layout: CameraBrowserLayout {
        CameraBrowserLayout.storedValue(layoutRawValue)
    }

    private var layoutSelection: Binding<CameraBrowserLayout> {
        Binding(
            get: { CameraBrowserLayout.storedValue(layoutRawValue) },
            set: { layoutRawValue = $0.rawValue }
        )
    }

    private var layoutPicker: some View {
        Picker("Camera layout", selection: layoutSelection) {
            ForEach(CameraBrowserLayout.allCases) { layout in
                Label(layout.title, systemImage: layout.systemImage)
                    .tag(layout)
            }
        }
        .pickerStyle(.segmented)
        .labelStyle(.iconOnly)
        .frame(width: 138)
        .accessibilityLabel("Camera layout")
    }

    private func gridColumns(for layout: CameraBrowserLayout) -> [GridItem] {
        let count = layout.gridColumnCount(horizontalSizeClass: horizontalSizeClass)
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.refL), count: count)
    }
}
