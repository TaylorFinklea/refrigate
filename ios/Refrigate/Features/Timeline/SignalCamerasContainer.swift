import SwiftUI

/// Live container for the redesigned Cameras gallery. Loads cameras + recent
/// events into `CameraStatus`, renders `SignalCamerasScreen` with real snapshots,
/// and pushes the existing live `CameraDetailScreen` on tap. Preserves the
/// motion-only notification deep-link (mirrors the prior `ConnectedCameras`).
@MainActor
struct SignalCamerasContainer: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService
    @Binding var deepLinkCameraName: String?

    @State private var statuses: [CameraStatus] = []
    @State private var frigateCameras: [Camera] = []
    @State private var state: LoadState = .loading
    @State private var path: [Camera] = []

    enum LoadState: Equatable { case loading, loaded, failed(String) }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                SignalCamerasScreen(
                    cameras: statuses,
                    onSelect: select,
                    thumbnails: thumbnails,
                    snapshotURL: { client.snapshotURL(camera: $0.id) }
                )
                overlay
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Camera.self) { camera in
                CameraDetailScreen(viewModel: detailViewModel(for: camera),
                                   thumbnails: thumbnails, client: client)
                    .id(camera.id)
            }
        }
        .task { await load() }
        // A motion-only notification tap deep-links here by camera name.
        .task(id: deepLinkCameraName) {
            guard let name = deepLinkCameraName else { return }
            path = [Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)]
            deepLinkCameraName = nil
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch state {
        case .loading where statuses.isEmpty:
            ProgressView().controlSize(.large).tint(Color.signalAccent)
        case .failed(let message) where statuses.isEmpty:
            ContentUnavailableView {
                Label("Couldn't load cameras", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
            .foregroundStyle(Color.signalFg)
        default:
            EmptyView()
        }
    }

    private func select(_ status: CameraStatus) {
        let camera = frigateCameras.first { $0.name == status.id }
            ?? Camera(name: status.id, enabled: true, trackedObjects: [], hasAudio: false)
        path.append(camera)
    }

    private func load() async {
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

    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}
