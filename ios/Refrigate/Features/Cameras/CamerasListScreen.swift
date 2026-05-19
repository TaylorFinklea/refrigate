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
            state = .failed(String(describing: error))
        }
    }
}

struct CamerasListScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void = {}
    var onSelectCamera: (Camera) -> Void = { _ in }

    var body: some View {
        content
            .navigationTitle("Cameras")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Sign Out", role: .destructive, action: onSignOut)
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
                List(cameras) { camera in
                    Button { onSelectCamera(camera) } label: {
                        CamerasListRow(camera: camera, service: thumbnails)
                    }
                    .buttonStyle(.plain)
                }
            }
        case .failed(let message):
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }
}
