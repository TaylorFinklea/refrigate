import SwiftUI

@MainActor
struct RootView: View {
    @State private var profileStore = ServerProfileStore()
    private let keychain = KeychainStore()
    private let session: HTTPSession = URLSession.shared

    var body: some View {
        Group {
            if let profile = profileStore.active {
                connectedView(for: profile)
            } else {
                ConnectionScreen(
                    viewModel: ConnectionViewModel(
                        session: session,
                        profileStore: profileStore,
                        keychain: keychain
                    )
                )
            }
        }
    }

    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        let client = makeClient(for: profile)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)

        TabView {
            NavigationStack {
                ConnectedCamerasList(client: client, thumbnails: thumbnails, onSignOut: signOut)
            }
            .tabItem { Label("Cameras", systemImage: "list.bullet") }

            NavigationStack {
                ConnectedGrid(client: client, thumbnails: thumbnails)
            }
            .tabItem { Label("Grid", systemImage: "square.grid.2x2") }

            NavigationStack {
                SettingsScreen(profile: profile, onSignOut: signOut)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
        }
    }

    private func makeClient(for profile: ServerProfile) -> FrigateClient {
        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token):
                http.authorization = .bearer(token)
            case .basic(let user, let pass):
                http.authorization = .basic(username: user, password: pass)
            case .frigateLogin:
                break
            }
        }
        return FrigateClient(http: http)
    }

    private func signOut() {
        if let profile = profileStore.active {
            try? keychain.clear(for: profile.id)
        }
        profileStore.clear()
    }
}

private struct ConnectedCamerasList: View {
    let client: FrigateClient
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void
    @State private var selected: Camera?

    var body: some View {
        CamerasListScreen(
            viewModel: CamerasViewModel(client: client),
            thumbnails: thumbnails,
            onSignOut: onSignOut,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(offerURL: client.webrtcURL(camera: camera.name), session: URLSession.shared)
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(4))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedGrid: View {
    let client: FrigateClient
    let thumbnails: ThumbnailService
    @State private var selected: Camera?

    var body: some View {
        GridScreen(
            viewModel: CamerasViewModel(client: client),
            thumbnails: thumbnails,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(offerURL: client.webrtcURL(camera: camera.name), session: URLSession.shared)
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(4))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}
