import SwiftUI

/// Live container for the Review feed. Loads `/api/review` items, renders
/// `SignalReviewScreen`, and on tap pushes the camera's detail screen opened at
/// the review moment. Mirrors `SignalCamerasContainer`'s ownership pattern.
@MainActor
struct SignalReviewContainer: View {
    let interceptor: ReloginInterceptor
    let client: FrigateClient
    let thumbnails: ThumbnailService

    @State private var items: [ReviewItem] = []
    @State private var state: SignalReviewScreen.LoadState = .loading
    @State private var path: [ReviewRoute] = []
    // Reused only for its cached detail view models (so a navigationDestination
    // re-eval doesn't rebuild the live stream); we never call its load().
    @State private var detail: CamerasDataSource

    struct ReviewRoute: Hashable { let camera: String; let date: Date }

    /// Open recorded playback a few seconds BEFORE the review start, so you see the
    /// lead-up to the event rather than landing mid-action.
    private let leadIn: TimeInterval = 5

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService) {
        self.interceptor = interceptor
        self.client = client
        self.thumbnails = thumbnails
        _detail = State(initialValue: CamerasDataSource(
            interceptor: interceptor, client: client, thumbnails: thumbnails))
    }

    var body: some View {
        NavigationStack(path: $path) {
            SignalReviewScreen(
                items: items,
                state: state,
                thumbnails: thumbnails,
                thumbnailURL: { client.reviewThumbnailURL($0) },
                onSelect: { path.append(ReviewRoute(camera: $0.camera, date: $0.start.addingTimeInterval(-leadIn))) },
                onMarkReviewed: { item in Task { await toggleReviewed(item) } },
                onRefresh: { await load() }
            )
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ReviewRoute.self) { route in
                CameraDetailScreen(
                    viewModel: detail.detailViewModel(for: camera(route.camera)),
                    thumbnails: thumbnails,
                    client: client,
                    interceptor: interceptor,
                    initialRecordedDate: route.date
                )
                .id(route.camera)
            }
        }
        .task { await load() }
    }

    private func camera(_ name: String) -> Camera {
        Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)
    }

    private func load() async {
        do {
            items = try await interceptor.execute { try await $0.review(limit: 100) }
            state = .loaded
        } catch {
            if items.isEmpty { state = .failed(friendlyMessage(for: error)) }
        }
    }

    private func toggleReviewed(_ item: ReviewItem) async {
        let target = !item.hasBeenReviewed
        // Optimistic local flip so the row updates immediately; reload reconciles.
        if let i = items.firstIndex(where: { $0.id == item.id }) {
            items[i] = item.withReviewed(target)
        }
        try? await interceptor.execute { try await $0.markReviewed(ids: [item.id], reviewed: target) }
        await load()
    }
}
