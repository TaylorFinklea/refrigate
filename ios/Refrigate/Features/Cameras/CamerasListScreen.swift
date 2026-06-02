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
        case .unauthorized: return "Frigate rejected the saved credentials. Sign out and re-enter them."
        case .notFound: return "Frigate didn't recognize the request."
        case .decoding: return "Frigate returned an unexpected response."
        }
    }
    return error.localizedDescription
}

struct CamerasListScreen: View {
    @State var viewModel: CamerasViewModel
    let thumbnails: ThumbnailService
    /// Drives NavigationSplitView column-detail rendering. A `List(selection:)`
    /// binding handles compact-width push and regular-width detail-column update
    /// from one source of truth — previously a Button+callback pattern set
    /// parent @State directly, which silently no-ops on iPhone because
    /// NavigationSplitView won't push to detail without a selection signal.
    @Binding var selection: Camera?

    var body: some View {
        content
            .navigationTitle("Cameras")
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
                List(selection: $selection) {
                    ForEach(cameras) { camera in
                        CamerasListRow(camera: camera, service: thumbnails)
                            .tag(camera)
                    }
                }
            }
        case .failed(let message):
            RefStateView(style: .error(title: "Couldn't load cameras", message: message))
        }
    }
}
