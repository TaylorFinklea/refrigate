import SwiftUI
import SwiftData

@MainActor
struct RootView: View {
    let modelContainer: ModelContainer

    @State private var profileStore = ServerProfileStore()
    @State private var router = NotificationRouter.shared
    @State private var selectedTab: Tab = .timeline
    @State private var deepLinkEventID: String?
    @State private var deepLinkCameraName: String?
    @State private var credentialRevision = 0
    private let keychain = KeychainStore()
    private let session: HTTPSession = URLSession.shared

    private enum Tab: Hashable {
        case timeline, cameras, events, settings
    }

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
        let http = makeHTTPClient(for: profile)
        let client = FrigateClient(http: http)
        let interceptor = makeInterceptor(http: http, profile: profile)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)
        let syncService = EventSyncService(modelContainer: modelContainer)

        // `.sidebarAdaptable` surfaces the TabView as an iPad sidebar on
        // regular-width devices and as the standard tab bar on iPhone /
        // compact iPad. Cameras owns its list/grid mode switching inside one
        // navigation stack so the user doesn't bounce between duplicate tabs
        // to choose the same camera.
        TabView(selection: $selectedTab) {
            // The Unified Timeline redesign — the default destination. Driven by
            // a live TimelineViewModel; capabilities default to degraded until
            // the Phase 6 recordings backend ships.
            SignalTimelineContainer(interceptor: interceptor, client: client, thumbnails: thumbnails)
                .id(credentialRevision)
                .tabItem { Label("Timeline", systemImage: "rectangle.stack") }
                .tag(Tab.timeline)

            ConnectedCameras(
                interceptor: interceptor,
                client: client,
                thumbnails: thumbnails,
                deepLinkCameraName: $deepLinkCameraName
            )
            .id(credentialRevision)
            .tabItem { Label("Cameras", systemImage: "list.bullet") }
            .tag(Tab.cameras)

            ConnectedEvents(
                client: client,
                interceptor: interceptor,
                thumbnails: thumbnails,
                syncService: syncService,
                deepLinkEventID: $deepLinkEventID,
                isActive: selectedTab == .events
            )
            .id(credentialRevision)
            .tabItem { Label("Events", systemImage: "sparkles") }
            .tag(Tab.events)

            NavigationStack {
                SettingsScreen(
                    profile: profile,
                    onSignOut: signOut,
                    session: session,
                    keychain: keychain,
                    onCredentialsUpdated: refreshCredentialConsumers,
                    notifierSettings: NotifierSettings.shared,
                    pushManager: PushManager.shared
                )
            }
            .tabItem { Label("Settings", systemImage: "gear") }
            .tag(Tab.settings)
        }
        .tabViewStyle(.sidebarAdaptable)
    }

    /// Routes a tapped notification to the Events tab's Event Detail screen.
    /// Only navigates when a profile is active and the pending value is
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
            selectedTab = .events
        } else if let camera = router.pendingCamera {
            // A motion-only alert with no event id — open the camera instead
            // of stranding the tap.
            deepLinkCameraName = camera
            selectedTab = .cameras
        }
        router.clearPending()
    }

    private func makeHTTPClient(for profile: ServerProfile) -> FrigateHTTPClient {
        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token): http.authorization = .bearer(token)
            case .basic(let user, let pass): http.authorization = .basic(username: user, password: pass)
            case .frigateLogin: break
            }
        }
        return http
    }

    private func makeInterceptor(http: FrigateHTTPClient, profile: ServerProfile) -> ReloginInterceptor {
        let keychain = self.keychain
        let id = profile.id
        return ReloginInterceptor(http: http, credential: { try? keychain.load(for: id) })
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

private struct ConnectedCameras: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService
    let deepLinkCameraName: Binding<String?>

    @State private var path: [Camera] = []

    var body: some View {
        NavigationStack(path: $path) {
            CamerasScreen(
                viewModel: CamerasViewModel(interceptor: interceptor),
                thumbnails: thumbnails
            )
            .navigationDestination(for: Camera.self) { camera in
                CameraDetailScreen(
                    viewModel: detailViewModel(for: camera),
                    thumbnails: thumbnails,
                    client: client
                )
                    .id(camera.id)
            }
        }
        // A motion-only notification tap deep-links here by camera name. The
        // full camera list isn't needed to open it — Camera is keyed by name,
        // so a name-only value reaches the same detail destination (live +
        // timeline work; metadata is just sparse until the config loads). Runs
        // on appear and whenever the pending name changes.
        .task(id: deepLinkCameraName.wrappedValue) {
            guard let name = deepLinkCameraName.wrappedValue else { return }
            path = [Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)]
            deepLinkCameraName.wrappedValue = nil
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedEvents: View {
    let client: FrigateClient
    let interceptor: ReloginInterceptor
    let thumbnails: ThumbnailService
    let syncService: EventSyncService
    let deepLinkEventID: Binding<String?>
    /// Whether the Events tab is frontmost. The sidebarAdaptable TabView keeps
    /// every tab mounted, so the poll must gate on this rather than rely on a
    /// (never-fired) onDisappear.
    let isActive: Bool

    @State private var filter = EventFilter()
    @State private var selected: CachedEvent?
    @State private var showingFilter = false
    @State private var availableCameras: [String] = []
    @State private var availableLabels: [String] = []
    @State private var oldestLoaded: Date?
    @State private var isInitialLoading = true
    @State private var loadMorePhase: LoadMorePhase = .idle
    /// Ids deleted this session, so an in-flight poll fetch (started before the
    /// delete) can't re-ingest a row the user just removed.
    @State private var deletedEventIDs: Set<String> = []

    var body: some View {
        NavigationSplitView {
            EventsListScreen(
                filter: filter,
                thumbnails: thumbnails,
                snapshotURL: { client.eventSnapshotURL(id: $0.id) },
                onRefresh: { await refresh() },
                onLoadMore: { await loadMore() },
                // List(selection:) drives both compact-mode push and
                // regular-mode detail-column update. Bridge it through a
                // computed binding so a tap also clears any stale deep-link —
                // user intent should always win over a notification from a
                // previous session.
                selection: Binding(
                    get: { selected },
                    set: { newValue in
                        if newValue != nil {
                            deepLinkEventID.wrappedValue = nil
                        }
                        selected = newValue
                    }
                ),
                onOpenFilter: { showingFilter = true },
                activeFilterCount: filter.activeCount,
                isInitialLoading: isInitialLoading,
                loadMorePhase: loadMorePhase
            )
            .id(filter)  // re-create the screen so onRefresh re-fetches when the filter changes
        } detail: {
            NavigationStack {
                eventDetail
            }
        }
        .sheet(isPresented: $showingFilter) {
            EventFilterSheet(
                filter: $filter,
                availableCameras: availableCameras,
                availableLabels: availableLabels
            )
        }
        .task { await loadCameraOptions() }
        .task(id: isActive) {
            // Foreground poll so new detections surface without a manual pull.
            // Runs only while the Events tab is frontmost (the task re-runs when
            // isActive flips); uses resetCursor:false so it never clobbers the
            // user's scroll-back pagination.
            guard isActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { break }
                await refresh(resetCursor: false)
            }
        }
        // When a notification deep-link arrives, drop any in-detail event
        // so the loader takes over the detail column on iPad.
        .onChange(of: deepLinkEventID.wrappedValue) { _, new in
            if new != nil { selected = nil }
        }
        // A filter change re-creates EventsListScreen via `.id(filter)`;
        // reset the paging cursor + UI phase so the new query starts from
        // its own initial-loading state instead of inheriting the prior
        // filter's end-reached or failed phase.
        .onChange(of: filter) { _, _ in
            isInitialLoading = true
            loadMorePhase = .idle
            oldestLoaded = nil
        }
    }

    @ViewBuilder
    private var eventDetail: some View {
        if let eventID = deepLinkEventID.wrappedValue {
            EventDetailLoader(eventID: eventID, interceptor: interceptor, client: client)
        } else if let event = selected {
            EventDetailScreen(
                event: event,
                snapshotURL: client.eventSnapshotURL(id: event.id),
                clipURL: client.eventClipURL(id: event.id),
                onDelete: {
                    do {
                        try await interceptor.execute { try await $0.deleteEvent(id: event.id) }
                    } catch FrigateError.notFound {
                        // Already gone on the server (e.g. a retried half-delete)
                        // — treat as success so the user doesn't loop on a row
                        // that no longer exists.
                    } catch {
                        return false
                    }
                    // Server delete is the source of truth; the local cache
                    // delete is best-effort. A SwiftData failure here must not
                    // report the (already-completed) server delete as failed.
                    deletedEventIDs.insert(event.id)
                    try? await syncService.delete(id: event.id)
                    selected = nil  // dismiss back to the list
                    return true
                }
            )
        } else {
            ContentUnavailableView(
                "Select an Event",
                systemImage: "sparkles",
                description: Text("Pick an event from the list to see its detection details.")
            )
        }
    }

    private func loadCameraOptions() async {
        guard availableCameras.isEmpty else { return }
        // Only commit on a successful fetch — a transient failure must not
        // overwrite the options with empties (which would also block the
        // availableCameras-empty retry on the next appearance).
        guard let cameras = try? await interceptor.execute({ try await $0.cameras() }) else { return }
        availableCameras = cameras.map(\.name)
        // Offer the labels the server actually tracks (plus any already-selected
        // label), instead of a hardcoded six that silently hid the rest.
        availableLabels = EventFilter.availableLabels(cameras: cameras, including: Array(filter.labels))
    }

    private func refresh(resetCursor: Bool = true) async {
        do {
            let fetched = try await interceptor.execute { c in
                try await c.events(
                    cameras: Array(filter.cameras),
                    labels: Array(filter.labels),
                    before: nil,
                    after: filter.range == .all ? nil : filter.range.cutoff(),
                    limit: 50
                )
            }
            // Drop ids the user just deleted so a poll fetch that overlapped the
            // delete can't resurrect the row.
            let events = fetched.filter { !deletedEventIDs.contains($0.id) }
            try await syncService.ingest(events)
            try await syncService.prune()
            // The background poll (resetCursor:false) must not touch pagination
            // state, or it would clobber the user's deep scroll-back. Only a
            // user-initiated refresh re-opens the paging window.
            if resetCursor {
                oldestLoaded = events.map(\.startTime).min()
                loadMorePhase = .idle
            }
        } catch {
            // Refresh failure leaves the cached feed visible.
        }
        if resetCursor { isInitialLoading = false }
    }

    private func loadMore() async {
        guard let before = oldestLoaded else {
            loadMorePhase = .endReached
            return
        }
        loadMorePhase = .loading
        do {
            let events = try await interceptor.execute { c in
                try await c.events(
                    cameras: Array(filter.cameras),
                    labels: Array(filter.labels),
                    before: before,
                    after: filter.range == .all ? nil : filter.range.cutoff(),
                    limit: 50
                )
            }
            if events.isEmpty {
                oldestLoaded = nil
                loadMorePhase = .endReached
                return
            }
            try await syncService.ingest(events)
            let pageOldest = events.map(\.startTime).min()
            // Only advance the cursor if this page actually went older,
            // otherwise the footer would loop forever on the same page.
            if let pageOldest, pageOldest < before {
                oldestLoaded = pageOldest
                loadMorePhase = .idle
            } else {
                oldestLoaded = nil
                loadMorePhase = .endReached
            }
        } catch {
            loadMorePhase = .failed("Couldn't load more events.")
        }
    }
}
