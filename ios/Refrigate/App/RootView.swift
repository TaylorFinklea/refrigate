import SwiftUI
import SwiftData

@MainActor
struct RootView: View {
    let modelContainer: ModelContainer

    @State private var profileStore = ServerProfileStore()
    @State private var router = NotificationRouter.shared
    @State private var selectedTab: Tab = .cameras
    @State private var deepLinkEventID: String?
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

        TabView(selection: $selectedTab) {
            NavigationStack {
                ConnectedCamerasList(
                    interceptor: interceptor,
                    client: client,
                    thumbnails: thumbnails,
                    onSignOut: signOut
                )
            }
            .tabItem { Label("Cameras", systemImage: "list.bullet") }
            .tag(Tab.cameras)

            NavigationStack {
                ConnectedGrid(interceptor: interceptor, client: client, thumbnails: thumbnails)
            }
            .tabItem { Label("Grid", systemImage: "square.grid.2x2") }
            .tag(Tab.grid)

            NavigationStack {
                ConnectedEvents(
                    client: client,
                    interceptor: interceptor,
                    thumbnails: thumbnails,
                    syncService: syncService,
                    deepLinkEventID: $deepLinkEventID
                )
            }
            .tabItem { Label("Events", systemImage: "sparkles") }
            .tag(Tab.events)

            NavigationStack {
                SettingsScreen(
                    profile: profile,
                    onSignOut: signOut,
                    notifierSettings: NotifierSettings.shared,
                    pushManager: PushManager.shared
                )
            }
            .tabItem { Label("Settings", systemImage: "gear") }
            .tag(Tab.settings)
        }
        .onChange(of: router.pendingEventID) { _, _ in consumePendingDeepLink() }
        .task { consumePendingDeepLink() }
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
}

private struct ConnectedCamerasList: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void
    @State private var selected: Camera?

    var body: some View {
        CamerasListScreen(
            viewModel: CamerasViewModel(interceptor: interceptor),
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
    @State private var selected: Camera?

    var body: some View {
        GridScreen(
            viewModel: CamerasViewModel(interceptor: interceptor),
            thumbnails: thumbnails,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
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

    private let standardLabels = ["person", "car", "dog", "cat", "bird", "bicycle"]

    var body: some View {
        EventsListScreen(
            filter: filter,
            thumbnails: thumbnails,
            snapshotURL: { client.eventSnapshotURL(id: $0.id) },
            onRefresh: { await refresh() },
            onLoadMore: { await loadMore() },
            onSelect: { selected = $0 },
            onOpenFilter: { showingFilter = true },
            activeFilterCount: filter.activeCount
        )
        .id(filter)  // re-create the screen so onRefresh re-fetches when the filter changes
        .navigationDestination(item: $selected) { event in
            EventDetailScreen(
                event: event,
                snapshotURL: client.eventSnapshotURL(id: event.id),
                clipURL: client.eventClipURL(id: event.id)
            )
        }
        .navigationDestination(item: deepLinkEventID) { eventID in
            EventDetailLoader(eventID: eventID, interceptor: interceptor, client: client)
        }
        .sheet(isPresented: $showingFilter) {
            EventFilterSheet(
                filter: $filter,
                availableCameras: availableCameras,
                availableLabels: standardLabels
            )
        }
        .task { await loadCameraOptions() }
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
        } catch {
            // Refresh failure leaves the cached feed visible.
        }
    }

    private func loadMore() async {
        guard let before = oldestLoaded else { return }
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
            guard !events.isEmpty else { return }
            try await syncService.ingest(events)
            let pageOldest = events.map(\.startTime).min()
            // Only advance the cursor if this page actually went older,
            // otherwise the footer would loop forever on the same page.
            if let pageOldest, pageOldest < before {
                oldestLoaded = pageOldest
            } else {
                oldestLoaded = nil
            }
        } catch {
            // Leave the cursor; the footer will retry on next appearance.
        }
    }
}
