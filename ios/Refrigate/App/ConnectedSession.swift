import Foundation

/// The per-profile dependency graph, built **once** per active profile (and
/// credential revision) rather than reconstructed in `RootView`'s body on every
/// render. Previously each container pinned whatever `FrigateClient` /
/// `ThumbnailService` instance existed when it first initialized — so tabs that
/// first-initialized at different times captured *different* instances and never
/// shared a thumbnail cache or interceptor state. One shared session fixes that
/// and removes the per-render allocation footgun every new surface would inherit.
@MainActor
final class ConnectedSession {
    let profile: ServerProfile
    let http: FrigateHTTPClient
    let client: FrigateClient
    let interceptor: ReloginInterceptor
    let thumbnails: ThumbnailService

    init(profile: ServerProfile, session: HTTPSession, keychain: KeychainStore) {
        self.profile = profile

        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token): http.authorization = .bearer(token)
            case .basic(let user, let pass): http.authorization = .basic(username: user, password: pass)
            case .frigateLogin: break
            }
        }
        self.http = http
        self.client = FrigateClient(http: http)

        let id = profile.id
        self.interceptor = ReloginInterceptor(http: http, credential: { try? keychain.load(for: id) })
        // Thumbnails get their OWN URLSession with the URL cache DISABLED: live
        // snapshots are always-unique-busted, so the shared client cache would only
        // bloat with never-reread entries and must never serve a stored stale frame.
        // The default config still shares HTTPCookieStorage.shared, so the Frigate
        // login cookie carries over.
        let thumbConfig = URLSessionConfiguration.default
        thumbConfig.urlCache = nil
        thumbConfig.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.thumbnails = ThumbnailService(session: URLSession(configuration: thumbConfig),
                                           baseURL: profile.serverURL)
    }
}
