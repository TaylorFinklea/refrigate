import SwiftUI

/// Live container for the Unified Timeline: owns the view model, loads from the
/// server, and renders the Signal timeline with push-to-detail. Capabilities
/// default to degraded (Phase 6 unbuilt) so the events-only path is exercised.
@MainActor
struct SignalTimelineContainer: View {
    @State private var viewModel: TimelineViewModel
    @State private var selected: TimelineEvent?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(interceptor: ReloginInterceptor) {
        _viewModel = State(initialValue: TimelineViewModel(interceptor: interceptor))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                content
                overlay
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $selected) { event in
                SignalEventDetailScreen(event: event, onBack: { selected = nil })
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    @ViewBuilder
    private var content: some View {
        if horizontalSizeClass == .regular {
            SignalLargeLayout(
                entries: viewModel.entries,
                cameras: viewModel.cameras,
                scrubber: viewModel.scrubber,
                capabilities: viewModel.capabilities,
                onSelect: { selected = $0 }
            )
        } else {
            SignalTimelineScreen(
                entries: viewModel.entries,
                cameras: viewModel.cameras,
                scrubber: viewModel.scrubber,
                capabilities: viewModel.capabilities,
                onSelect: { selected = $0 }
            )
        }
    }

    @ViewBuilder
    private var overlay: some View {
        switch viewModel.state {
        case .loading where viewModel.entries.isEmpty:
            ProgressView().controlSize(.large).tint(Color.signalAccent)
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
