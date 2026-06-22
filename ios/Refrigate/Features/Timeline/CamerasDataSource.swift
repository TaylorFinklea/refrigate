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
    var state: LoadState = .loading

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
           let cached = listCache.load(key: cacheKey) {
            statuses = cached
            state = .loaded
        }
        do {
            let cameras = try await interceptor.execute { try await $0.cameras() }
            let events = try await interceptor.execute { try await $0.events(
                cameras: [], labels: [], before: nil, after: nil, limit: 50) }
            let mapped = events.map(TimelineViewModel.timelineEvent(from:))
            frigateCameras = cameras
            statuses = TimelineViewModel.cameraStatuses(cameras: cameras, events: mapped)
            state = .loaded
            if FeatureFlags.coldStartCache { listCache.store(statuses, key: cacheKey) }
        } catch {
            if statuses.isEmpty { state = .failed(friendlyMessage(for: error)) }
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
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(6))
        let viewModel = CameraDetailViewModel(camera: camera, coordinator: coordinator)
        detailViewModels[camera.name] = viewModel
        return viewModel
    }

    func snapshotURL(for camera: CameraStatus) -> URL {
        client.snapshotURL(camera: camera.id)
    }
}
