import SwiftUI

/// Live container for the redesigned Cameras gallery. Loads cameras + recent
/// events into `CameraStatus`, renders `SignalCamerasScreen` with real snapshots,
/// and pushes the existing live `CameraDetailScreen` on tap. Preserves the
/// motion-only notification deep-link (mirrors the prior `ConnectedCameras`).
@MainActor
struct SignalCamerasContainer: View {
    // Owned via @State so the loaded camera state survives RootView re-renders
    // (e.g. tab switches). A plain `let` recreated by the parent each render
    // would blank the gallery; `.id(credentialRevision)` still resets it.
    @State private var dataSource: CamerasDataSource
    let client: FrigateClient
    @Binding var deepLinkCameraName: String?

    @State private var path: [Camera] = []

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService,
         deepLinkCameraName: Binding<String?>, cacheKey: String = "") {
        self.client = client
        _dataSource = State(initialValue: CamerasDataSource(
            interceptor: interceptor, client: client, thumbnails: thumbnails, cacheKey: cacheKey))
        _deepLinkCameraName = deepLinkCameraName
    }

    var body: some View {
        NavigationStack(path: $path) {
            grid
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Camera.self) { camera in
                CameraDetailScreen(viewModel: dataSource.detailViewModel(for: camera),
                                   thumbnails: dataSource.thumbnails, client: client,
                                   interceptor: dataSource.interceptor)
                    .id(camera.id)
            }
        }
        .task { await dataSource.load() }
        // A motion-only notification tap deep-links here by camera name.
        .task(id: deepLinkCameraName) {
            guard let name = deepLinkCameraName else { return }
            path = [Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)]
            deepLinkCameraName = nil
        }
    }

    /// The grid + loading/failed overlay. The tap-to-refresh stale banner is added
    /// ONLY when the cold-start cache flag is on (the only mode that can show stale
    /// cached data); flag-off is byte-for-byte unchanged. We deliberately do NOT
    /// attach `.refreshable` here: a pull-to-refresh control on this free-scrolling
    /// grid fights a fast fling and makes the scroll stick/jitter, so recovery is a
    /// tappable banner instead of a pull gesture.
    @ViewBuilder
    private var grid: some View {
        let base = ZStack {
            SignalCamerasScreen(
                cameras: dataSource.statuses,
                groups: dataSource.groups,
                onSelect: select,
                thumbnails: dataSource.thumbnails,
                snapshotURL: { dataSource.snapshotURL(for: $0) },
                makeLiveViewModel: { dataSource.liveWallViewModel(for: $0) }
            )
            overlay
        }
        if FeatureFlags.coldStartCache {
            base.overlay(alignment: .top) {
                if dataSource.refreshFailed { staleBanner }
            }
        } else {
            base
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch dataSource.state {
        case .loading where dataSource.statuses.isEmpty:
            ProgressView().controlSize(.large).tint(Color.signalAccent)
        case .failed(let message) where dataSource.statuses.isEmpty:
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

    /// Shown when a refresh failed while cached cameras are on screen (cold-start
    /// cache): tells the user the grid is last-known and TAPS to refresh (not a
    /// pull gesture — that would conflict with the grid's fling scrolling).
    private var staleBanner: some View {
        Button { Task { await dataSource.load() } } label: {
            Label("Showing last-known cameras — tap to refresh", systemImage: "arrow.clockwise")
                .font(.signal(11, .semibold))
                .foregroundStyle(Color.signalBg)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.signalAccent, in: Capsule())
        }
        .buttonStyle(.plain)
            .padding(.top, 10)
            .shadow(radius: 4, y: 2)
    }

    private func select(_ status: CameraStatus) {
        path.append(dataSource.select(status))
    }
}
