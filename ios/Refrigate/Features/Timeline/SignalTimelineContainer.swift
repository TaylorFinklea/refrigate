import SwiftData
import SwiftUI

/// Live container for the Unified Timeline: owns the view model, loads from the
/// server, and renders the Signal timeline with push-to-detail. Capabilities
/// default to degraded (Phase 6 unbuilt) so the events-only path is exercised.
@MainActor
struct SignalTimelineContainer: View {
    @State private var viewModel: TimelineViewModel
    @State private var selected: TimelineEvent?
    @State private var scrubTarget: ScrubTarget?
    @State private var liveCamera: Camera?
    @Binding private var deepLinkEventID: String?

    /// A recorded-player destination: a camera + the timestamp to focus. Drives
    /// the full-screen scrubber, opened from the event-detail "Timeline" button
    /// or a tap on the bottom footage scrubber.
    private struct ScrubTarget: Identifiable {
        let id = UUID()
        let cameraID: String
        let displayName: String
        let time: Date
    }
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase

    private let interceptor: ReloginInterceptor
    private let client: FrigateClient

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService,
         modelContainer: ModelContainer, deepLinkEventID: Binding<String?>) {
        self.interceptor = interceptor
        self.client = client
        _viewModel = State(initialValue: TimelineViewModel(
            interceptor: interceptor, client: client, thumbnails: thumbnails,
            modelContainer: modelContainer))
        _deepLinkEventID = deepLinkEventID
    }

    var body: some View {
        NavigationStack {
            ZStack {
                content
                overlay
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $selected) { event in
                SignalEventDetailScreen(
                    event: event,
                    snapshotURL: viewModel.snapshotURL(for: event),
                    clipURL: viewModel.clipURL(for: event),
                    thumbnails: viewModel.thumbnails,
                    onBack: { selected = nil },
                    onOpenTimeline: {
                        scrubTarget = ScrubTarget(cameraID: event.cameraID,
                                                  displayName: event.camera, time: event.start)
                    },
                    onDelete: { await viewModel.delete(event) }
                )
                .toolbar(.hidden, for: .navigationBar)
            }
            // iPad: tapping the Timeline viewer opens the focused camera's live
            // view — the same proven CameraDetailScreen the Cameras tab pushes.
            .navigationDestination(item: $liveCamera) { camera in
                CameraDetailScreen(viewModel: liveDetailViewModel(for: camera),
                                   thumbnails: viewModel.thumbnails, client: client,
                                   interceptor: interceptor)
                    .id(camera.id)
            }
        }
        // "Open in Timeline" / scrubber tap → full-screen recorded scrubber.
        .fullScreenCover(item: $scrubTarget) { target in
            SignalRecordedScrubberContainer(
                cameraID: target.cameraID,
                displayName: target.displayName,
                interceptor: interceptor,
                client: client,
                focusTime: target.time,
                onClose: { scrubTarget = nil }
            )
        }
        // Initial load, then a gentle foreground poll so new detections surface.
        // Keyed on active-ness so the loop stops when the app is backgrounded
        // (no off-screen network) and resumes on return to the foreground.
        .task(id: scenePhase == .active) {
            guard scenePhase == .active else { return }
            await viewModel.load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { break }
                await viewModel.load(showLoading: false)
            }
        }
        .refreshable { await viewModel.load(showLoading: false, forceProbe: true) }
        // A tapped event notification deep-links here: fetch it by id and push
        // the detail. Best-effort — a gone/unreachable event just clears.
        .task(id: deepLinkEventID) {
            guard let id = deepLinkEventID else { return }
            if let event = await viewModel.event(byID: id) { selected = event }
            deepLinkEventID = nil
        }
    }

    @ViewBuilder
    private var content: some View {
        if horizontalSizeClass == .regular {
            SignalLargeLayout(
                entries: viewModel.entries,
                cameras: viewModel.cameras,
                scrubber: viewModel.scrubber,
                capabilities: viewModel.capabilities,
                onSelect: { selected = $0 },
                onSeekTime: openScrubber(at:),
                thumbnails: viewModel.thumbnails,
                snapshotURL: { viewModel.snapshotURL(for: $0) },
                cameraSnapshotURL: { viewModel.cameraSnapshotURL(for: $0) },
                onOpenCamera: openLive(_:),
                footageSpans: viewModel.footageSpans,
                footageEvents: viewModel.footageEvents,
                footageWindow: viewModel.footageWindow
            )
        } else {
            SignalTimelineScreen(
                entries: viewModel.entries,
                cameras: viewModel.cameras,
                scrubber: viewModel.scrubber,
                capabilities: viewModel.capabilities,
                onSelect: { selected = $0 },
                onSeekTime: openScrubber(at:),
                thumbnails: viewModel.thumbnails,
                snapshotURL: { viewModel.snapshotURL(for: $0) },
                cameraSnapshotURL: { viewModel.cameraSnapshotURL(for: $0) },
                footageSpans: viewModel.footageSpans,
                footageEvents: viewModel.footageEvents,
                footageWindow: viewModel.footageWindow
            )
        }
    }

    /// A tapped scrubber time → open the recorded player at that wall-clock time.
    private func openScrubber(at date: Date) {
        guard let dest = viewModel.scrubDestination(at: date) else { return }
        scrubTarget = ScrubTarget(cameraID: dest.cameraID,
                                  displayName: dest.displayName, time: dest.time)
    }

    /// iPad Timeline viewer tap → push the focused camera's live detail.
    private func openLive(_ status: CameraStatus) {
        liveCamera = Camera(name: status.id, enabled: true, trackedObjects: [], hasAudio: false)
    }

    /// Builds the live-stream view model the same way the Cameras tab does
    /// (a fresh WebRTC player + coordinator per camera, so no stale state leaks).
    private func liveDetailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }

    @ViewBuilder
    private var overlay: some View {
        switch viewModel.state {
        case .loading where viewModel.entries.isEmpty:
            SignalSkeletonRows()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.top, 112)
                .background(Color.signalBg)
                .allowsHitTesting(false)
        case .failed(let message) where viewModel.entries.isEmpty:
            ContentUnavailableView {
                Label("Couldn't load the timeline", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            }
            .foregroundStyle(Color.signalFg)
        case .loaded where viewModel.entries.isEmpty:
            ContentUnavailableView("No events today", systemImage: "sparkles",
                                   description: Text("Detections across your cameras show up here."))
                .foregroundStyle(Color.signalFg)
        default:
            EmptyView()
        }
    }
}
