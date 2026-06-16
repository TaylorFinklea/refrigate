import SwiftData
import SwiftUI

/// Live container for the Unified Timeline: owns the view model, loads from the
/// server, and renders the Signal timeline with push-to-detail. Capabilities
/// default to degraded (Phase 6 unbuilt) so the events-only path is exercised.
@MainActor
struct SignalTimelineContainer: View {
    @State private var viewModel: TimelineViewModel
    @State private var selected: TimelineEvent?
    @State private var scrubEvent: TimelineEvent?
    @Binding private var deepLinkEventID: String?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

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
                    onOpenTimeline: { scrubEvent = event },
                    onDelete: { await viewModel.delete(event) }
                )
                .toolbar(.hidden, for: .navigationBar)
            }
        }
        // "Open in Timeline" → full-screen recorded scrubber for that camera/time.
        .fullScreenCover(item: $scrubEvent) { event in
            SignalRecordedScrubberContainer(
                cameraID: event.cameraID,
                displayName: event.camera,
                interceptor: interceptor,
                client: client,
                focusTime: event.start,
                onClose: { scrubEvent = nil }
            )
        }
        // Initial load, then a gentle foreground poll so new detections surface.
        .task {
            await viewModel.load()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { break }
                await viewModel.load(showLoading: false)
            }
        }
        .refreshable { await viewModel.load(showLoading: false) }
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
                thumbnails: viewModel.thumbnails,
                snapshotURL: { viewModel.snapshotURL(for: $0) }
            )
        } else {
            SignalTimelineScreen(
                entries: viewModel.entries,
                cameras: viewModel.cameras,
                scrubber: viewModel.scrubber,
                capabilities: viewModel.capabilities,
                onSelect: { selected = $0 },
                thumbnails: viewModel.thumbnails,
                snapshotURL: { viewModel.snapshotURL(for: $0) },
                cameraSnapshotURL: { viewModel.cameraSnapshotURL(for: $0) }
            )
        }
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
