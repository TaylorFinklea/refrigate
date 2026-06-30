import SwiftUI

/// Extracted camera-load logic shared by `SignalCamerasContainer` (iPhone/
/// compact) and `iPadCamerasSplitView` (iPad/regular-width). Each surface owns
/// its own instance via `@State` (so loaded state survives parent re-renders);
/// this just removes the duplicated load/select/detail-VM plumbing.
@MainActor
@Observable
final class CamerasDataSource {
    enum LoadState: Equatable {
        case loading, loaded, failed(String)
    }

    var statuses: [CameraStatus] = []
    var frigateCameras: [Camera] = []
    /// Frigate camera groups (from `/api/config`) — drives the grid's group filter.
    var groups: [CameraGroup] = []
    var state: LoadState = .loading
    /// True when a refresh failed while cached statuses are still on screen — the
    /// grid is showing last-known (possibly stale) data. Drives a banner + lets the
    /// screen offer pull-to-refresh recovery instead of silently trusting the cache.
    private(set) var refreshFailed = false

    let interceptor: ReloginInterceptor
    private let client: FrigateClient
    let thumbnails: ThumbnailService
    /// Per-server key for the cold-start camera-list cache, so switching profiles
    /// never renders another deployment's cameras.
    private let cacheKey: String
    private let listCache = CameraListCache()

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService,
         cacheKey: String = "") {
        self.interceptor = interceptor
        self.client = client
        self.thumbnails = thumbnails
        self.cacheKey = cacheKey
    }

    func load() async {
        // Cold-start cache (flag-gated): render the grid immediately from the last
        // persisted camera list, then refresh below. OFF → unchanged: statuses
        // start empty, so the container shows its spinner until the fetch returns.
        if FeatureFlags.coldStartCache, statuses.isEmpty,
           let cached = await listCache.load(key: cacheKey) {
            statuses = cached
            state = .loaded
        }
        do {
            // One /api/config fetch yields both the camera list AND the groups.
            let config = try await interceptor.execute { try await $0.config() }
            let cameras = config.cameras
            let events = try await interceptor.execute { try await $0.events(
                cameras: [], labels: [], before: nil, after: nil, limit: 50) }
            let mapped = events.map(TimelineViewModel.timelineEvent(from:))
            frigateCameras = cameras
            groups = config.groups
            statuses = TimelineViewModel.cameraStatuses(cameras: cameras, events: mapped)
            state = .loaded
            refreshFailed = false
            if FeatureFlags.coldStartCache { await listCache.store(statuses, key: cacheKey) }
        } catch {
            // No cached grid showing → surface the error as before. Cached grid
            // showing → keep it but flag the failed refresh so the UI can warn +
            // offer retry, instead of presenting stale data as confidently live.
            if statuses.isEmpty { state = .failed(friendlyMessage(for: error)) }
            else { refreshFailed = true }
        }
    }

    func select(_ status: CameraStatus) -> Camera {
        frigateCameras.first { $0.name == status.id }
            ?? Camera(name: status.id, enabled: true, trackedObjects: [], hasAudio: false)
    }

    /// Cached per camera so a navigationDestination re-evaluation reuses the
    /// existing view model instead of building a fresh WebRTCPlayer +
    /// StreamCoordinator under the user (which would tear down and re-create the
    /// live stream mid-view). Bounded by the camera count; non-displayed VMs hold
    /// a stopped stream (start/stop are driven by the detail view's lifecycle).
    @ObservationIgnored private var detailViewModels: [String: CameraDetailViewModel] = [:]

    func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        if let existing = detailViewModels[camera.name] { return existing }
        let viewModel = Self.makeLiveViewModel(for: camera, client: client)
        detailViewModels[camera.name] = viewModel
        return viewModel
    }

    /// Build a fresh live view model (WebRTC + coordinator). Shared by the detail
    /// cache above and the live wall — the wall needs its OWN instances (not the
    /// cached detail ones), since a player's UIView can't be hosted in two places.
    static func makeLiveViewModel(for camera: Camera, client: FrigateClient,
                                  fillTile: Bool = false) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name),
                                  videoContentMode: fillTile ? .scaleAspectFill : .scaleAspectFit)
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }

    func snapshotURL(for camera: CameraStatus) -> URL {
        client.snapshotURL(camera: camera.id)
    }

    /// A live wall tile's own view model for `status` (separate from the detail cache).
    func liveWallViewModel(for status: CameraStatus) -> CameraDetailViewModel {
        Self.makeLiveViewModel(for: select(status), client: client, fillTile: true)
    }
}
