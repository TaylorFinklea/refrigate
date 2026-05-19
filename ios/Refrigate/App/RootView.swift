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
        let camerasVM = CamerasViewModel(client: client)

        TabView {
            CamerasListScreen(viewModel: camerasVM, onSignOut: signOut)
                .tabItem { Label("Cameras", systemImage: "camera") }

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
                // No Authorization header needed — the frigate_token cookie set during
                // /api/login is automatically attached by URLSession's HTTPCookieStorage.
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
