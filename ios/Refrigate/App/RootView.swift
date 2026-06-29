import SwiftUI

private enum AppTab: Hashable {
    case timeline, cameras, review, settings
}

@MainActor
struct RootView: View {
    @State private var profileStore = ServerProfileStore()
    @State private var router = NotificationRouter.shared
    // Open on Cameras — the owner usually wants the live view first; Timeline is
    // a deliberate nav for reviewing events. (Notification deep-links still
    // override this per-tap below.)
    @State private var selectedTab: AppTab = .cameras
    @State private var deepLinkEventID: String?
    @State private var deepLinkCameraName: String?
    @State private var credentialRevision = 0
    private let keychain = KeychainStore()
    private let session: HTTPSession = URLSession.shared
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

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
        // Mounted at the top level so a notification tap that arrives while
        // signed out is consumed (or discarded as stale) as soon as the user
        // signs in — and never strands a deep-link inside the unmounted
        // connected tree.
        .onChange(of: router.pendingEventID) { _, _ in consumePendingDeepLink() }
        .onChange(of: router.pendingCamera) { _, _ in consumePendingDeepLink() }
        .onChange(of: profileStore.active?.id) { _, _ in consumePendingDeepLink() }
        .task { consumePendingDeepLink() }
    }

    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        ConnectedRoot(
            profile: profile,
            session: session,
            keychain: keychain,
            selectedTab: $selectedTab,
            deepLinkEventID: $deepLinkEventID,
            deepLinkCameraName: $deepLinkCameraName,
            onSignOut: signOut,
            onCredentialsUpdated: refreshCredentialConsumers
        )
        // Identity = active profile + credential revision: switching profiles OR
        // updating credentials recreates the whole connected graph (with fresh
        // auth) cleanly, replacing the old per-container `.id(credentialRevision)`.
        .id("\(profile.id)-\(credentialRevision)")
    }

    /// Routes a tapped notification: an event id opens the Timeline tab (which
    /// fetches it + pushes the detail), a motion-only camera opens the Cameras
    /// tab. Only navigates when a profile is active and the pending value is
    /// fresh — otherwise the value is dropped so a stale tap from a previous
    /// session can't hijack the next sign-in.
    private func consumePendingDeepLink() {
        guard router.pendingEventID != nil || router.pendingCamera != nil else { return }
        guard profileStore.active != nil else { return }
        guard router.hasFreshPending else {
            router.clearPending()
            return
        }
        if let id = router.pendingEventID {
            deepLinkEventID = id
            selectedTab = .timeline
        } else if let camera = router.pendingCamera {
            // A motion-only alert with no event id — open the camera instead
            // of stranding the tap.
            deepLinkCameraName = camera
            selectedTab = .cameras
        }
        router.clearPending()
    }

    private func signOut() {
        // Tell the notifier to stop pushing here (best-effort; failures surface
        // via PushManager.status). Uses PushManager's own settings, not the
        // profile, so the teardown below doesn't race it.
        Task { await PushManager.shared.deregister() }
        if let profile = profileStore.active {
            // Clear the Frigate session cookie so the frigate_token JWT doesn't
            // persist for the next profile (or a re-add of the same server) and
            // get silently re-attached by the players/clients.
            Self.clearCookies(for: profile.serverURL)
            try? keychain.clear(for: profile.id)
        }
        router.clearPending()
        profileStore.clear()
    }

    /// Removes every cookie HTTPCookieStorage holds for the server's host.
    /// Host-scoped and scheme-agnostic — matches on the cookie domain rather
    /// than `cookies(for:)`, which filters by scheme/path and would skip a
    /// Secure (https) cookie when matched against any other scheme.
    static func clearCookies(for serverURL: URL) {
        guard let host = serverURL.host else { return }
        let storage = HTTPCookieStorage.shared
        for cookie in storage.cookies ?? [] where Self.cookie(cookie, matchesHost: host) {
            storage.deleteCookie(cookie)
        }
    }

    /// Whether a cookie's domain covers `host` — an exact match, or a
    /// leading-dot parent domain (`.example.com` covers `cam.example.com`).
    static func cookie(_ cookie: HTTPCookie, matchesHost host: String) -> Bool {
        let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
        return host == domain || host.hasSuffix("." + domain)
    }

    private func refreshCredentialConsumers() {
        credentialRevision += 1
    }
}

/// Hosts the connected app (the 3-tab UI) for one active profile. Owns the
/// `ConnectedSession` so the whole per-profile dependency graph is built exactly
/// once and shared by every tab. The parent keys this view on
/// `profile.id + credentialRevision`, so a profile switch or a credential update
/// recreates it (and the session) cleanly.
private struct ConnectedRoot: View {
    @State private var connected: ConnectedSession
    let profile: ServerProfile
    let session: HTTPSession
    let keychain: KeychainStore
    @Binding var selectedTab: AppTab
    @Binding var deepLinkEventID: String?
    @Binding var deepLinkCameraName: String?
    let onSignOut: () -> Void
    let onCredentialsUpdated: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(profile: ServerProfile, session: HTTPSession, keychain: KeychainStore,
         selectedTab: Binding<AppTab>,
         deepLinkEventID: Binding<String?>, deepLinkCameraName: Binding<String?>,
         onSignOut: @escaping () -> Void, onCredentialsUpdated: @escaping () -> Void) {
        self.profile = profile
        self.session = session
        self.keychain = keychain
        _selectedTab = selectedTab
        _deepLinkEventID = deepLinkEventID
        _deepLinkCameraName = deepLinkCameraName
        self.onSignOut = onSignOut
        self.onCredentialsUpdated = onCredentialsUpdated
        _connected = State(initialValue: ConnectedSession(profile: profile, session: session, keychain: keychain))
    }

    var body: some View {
        // `.sidebarAdaptable` surfaces the TabView as an iPad sidebar on
        // regular-width devices and the standard tab bar on iPhone / compact iPad.
        TabView(selection: $selectedTab) {
            // The Unified Timeline — driven by a live TimelineViewModel.
            SignalTimelineContainer(
                interceptor: connected.interceptor,
                client: connected.client,
                thumbnails: connected.thumbnails,
                deepLinkEventID: $deepLinkEventID
            )
            .tabItem { Label("Timeline", systemImage: "rectangle.stack") }
            .tag(AppTab.timeline)

            Group {
                if horizontalSizeClass == .regular {
                    iPadCamerasSplitView(
                        interceptor: connected.interceptor,
                        client: connected.client,
                        thumbnails: connected.thumbnails,
                        deepLinkCameraName: $deepLinkCameraName,
                        cacheKey: "\(connected.profile.id)"
                    )
                } else {
                    SignalCamerasContainer(
                        interceptor: connected.interceptor,
                        client: connected.client,
                        thumbnails: connected.thumbnails,
                        deepLinkCameraName: $deepLinkCameraName,
                        cacheKey: "\(connected.profile.id)"
                    )
                }
            }
            .tabItem { Label("Cameras", systemImage: "square.grid.2x2") }
            .tag(AppTab.cameras)

            SignalReviewContainer(
                interceptor: connected.interceptor,
                client: connected.client,
                thumbnails: connected.thumbnails
            )
            .tabItem { Label("Review", systemImage: "exclamationmark.bubble") }
            .tag(AppTab.review)

            NavigationStack {
                SignalSettingsScreen(
                    profile: profile,
                    onSignOut: onSignOut,
                    session: session,
                    keychain: keychain,
                    onCredentialsUpdated: onCredentialsUpdated,
                    notifierSettings: NotifierSettings.shared,
                    pushManager: PushManager.shared
                )
            }
            .tabItem { Label("Settings", systemImage: "gear") }
            .tag(AppTab.settings)
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}
