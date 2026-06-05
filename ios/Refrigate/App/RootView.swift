import SwiftUI
import SwiftData

@MainActor
struct RootView: View {
    let modelContainer: ModelContainer

    @State private var profileStore = ServerProfileStore()
    @State private var router = NotificationRouter.shared
    @State private var selectedTab: Tab = .cameras
    @State private var deepLinkEventID: String?
    @State private var credentialRevision = 0
    private let keychain = KeychainStore()
    private let session: HTTPSession = URLSession.shared

    private enum Tab: Hashable {
        case cameras, grid, events, settings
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
        // compact iPad. Inner NavigationSplitViews give each content tab a
        // proper list+detail layout on iPad while collapsing to a pushable
        // stack on iPhone — both form factors get a native experience from
        // one codebase.
        TabView(selection: $selectedTab) {
            ConnectedCamerasList(
                interceptor: interceptor,
                client: client,
                thumbnails: thumbnails
            )
            .id(credentialRevision)
            .tabItem { Label("Cameras", systemImage: "list.bullet") }
            .tag(Tab.cameras)

            ConnectedGrid(interceptor: interceptor, client: client, thumbnails: thumbnails)
                .id(credentialRevision)
                .tabItem { Label("Grid", systemImage: "square.grid.2x2") }
                .tag(Tab.grid)

            ConnectedEvents(
                client: client,
                interceptor: interceptor,
                thumbnails: thumbnails,
                syncService: syncService,
                deepLinkEventID: $deepLinkEventID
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
        guard router.pendingEventID != nil else { return }
        guard profileStore.active != nil else { return }
        guard router.hasFreshPending, let id = router.pendingEventID else {
            router.clearPending()
            return
        }
        deepLinkEventID = id
        selectedTab = .events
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
        Task { await PushManager.shared.deregister() }
        if let profile = profileStore.active {
            try? keychain.clear(for: profile.id)
        }
        router.clearPending()
        profileStore.clear()
    }

    private func refreshCredentialConsumers() {
        credentialRevision += 1
    }
}

private struct ConnectedCamerasList: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService
    @State private var selected: Camera?

    var body: some View {
        NavigationSplitView {
            CamerasListScreen(
                viewModel: CamerasViewModel(interceptor: interceptor),
                thumbnails: thumbnails,
                selection: $selected
            )
        } detail: {
            // The selection binding is what makes NavigationSplitView push
            // CameraDetailScreen onto the navigation stack on iPhone (compact
            // width) AND swap the detail column on iPad — earlier Button +
            // @State pattern only set state, which iPad picked up but iPhone
            // silently ignored. `.id(selected.id)` rebuilds the screen per
            // camera so the WebRTC factory and stream coordinator are fresh.
            NavigationStack {
                if let camera = selected {
                    CameraDetailScreen(viewModel: detailViewModel(for: camera), thumbnails: thumbnails)
                        .id(camera.id)
                } else {
                    ContentUnavailableView(
                        "Select a Camera",
                        systemImage: "camera.viewfinder",
                        description: Text("Pick a camera from the list to start the live view.")
                    )
                }
            }
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedGrid: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService

    var body: some View {
        // Grid uses a plain NavigationStack — not NavigationSplitView — so
        // the LazyVGrid takes the full main area on iPad instead of being
        // squashed into a ~330pt sidebar with a "Select a Camera"
        // placeholder duplicating what the Cameras tab already does.
        // Tapping a GridTile (which wraps content in NavigationLink) pushes
        // CameraDetailScreen via the .navigationDestination below.
        NavigationStack {
            GridScreen(
                viewModel: CamerasViewModel(interceptor: interceptor),
                thumbnails: thumbnails
            )
            .navigationDestination(for: Camera.self) { camera in
                CameraDetailScreen(viewModel: detailViewModel(for: camera), thumbnails: thumbnails)
            }
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedEvents: View {
    let client: FrigateClient
    let interceptor: ReloginInterceptor
    let thumbnails: ThumbnailService
    let syncService: EventSyncService
    let deepLinkEventID: Binding<String?>

    @State private var filter = EventFilter()
    @State private var selected: CachedEvent?
    @State private var showingFilter = false
    @State private var availableCameras: [String] = []
    @State private var oldestLoaded: Date?
    @State private var isInitialLoading = true
    @State private var loadMorePhase: LoadMorePhase = .idle

    private let standardLabels = ["person", "car", "dog", "cat", "bird", "bicycle"]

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
                availableLabels: standardLabels
            )
        }
        .task { await loadCameraOptions() }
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
                clipURL: client.eventClipURL(id: event.id)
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
        let cameras = try? await interceptor.execute { try await $0.cameras() }
        availableCameras = (cameras ?? []).map(\.name)
    }

    private func refresh() async {
        do {
            let events = try await interceptor.execute { c in
                try await c.events(
                    cameras: Array(filter.cameras),
                    labels: Array(filter.labels),
                    before: nil,
                    after: filter.range == .all ? nil : filter.range.cutoff(),
                    limit: 50
                )
            }
            try await syncService.ingest(events)
            try await syncService.prune()
            oldestLoaded = events.map(\.startTime).min()
            // A fresh refresh re-opens the paging window — if the user
            // earlier hit end-of-history, more recent events may have
            // arrived since.
            loadMorePhase = .idle
        } catch {
            // Refresh failure leaves the cached feed visible.
        }
        isInitialLoading = false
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
