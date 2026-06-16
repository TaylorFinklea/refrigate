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

    private let interceptor: ReloginInterceptor
    private let client: FrigateClient
    let thumbnails: ThumbnailService

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService) {
        self.interceptor = interceptor
        self.client = client
        self.thumbnails = thumbnails
    }

    func load() async {
        do {
            let cameras = try await interceptor.execute { try await $0.cameras() }
            let events = try await interceptor.execute { try await $0.events(
                cameras: [], labels: [], before: nil, after: nil, limit: 50) }
            let mapped = events.map(TimelineViewModel.timelineEvent(from:))
            frigateCameras = cameras
            statuses = TimelineViewModel.cameraStatuses(cameras: cameras, events: mapped)
            state = .loaded
        } catch {
            if statuses.isEmpty { state = .failed(friendlyMessage(for: error)) }
        }
    }

    func select(_ status: CameraStatus) -> Camera {
        frigateCameras.first { $0.name == status.id }
            ?? Camera(name: status.id, enabled: true, trackedObjects: [], hasAudio: false)
    }

    func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }

    func snapshotURL(for camera: CameraStatus) -> URL {
        client.snapshotURL(camera: camera.id)
    }
}
