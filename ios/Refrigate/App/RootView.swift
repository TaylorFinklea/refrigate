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
                CamerasListScreen(
                    viewModel: CamerasViewModel(client: client),
                    thumbnails: thumbnails,
                    onSignOut: signOut
                )
            }
            .tabItem { Label("Cameras", systemImage: "list.bullet") }

            NavigationStack {
                GridScreen(
                    viewModel: CamerasViewModel(client: client),
                    thumbnails: thumbnails
                )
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
