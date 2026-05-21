import SwiftUI

/// Fetches an event by id and then shows `EventDetailScreen`. The notification
/// deep-link lands here because a tapped alert may reference an event that
/// isn't in the SwiftData cache yet — the loader fetches it from
/// `/api/events/<id>` and builds an unattached `CachedEvent` purely for
/// display (the regular Events refresh owns the persistent cache).
struct EventDetailLoader: View {
    let eventID: String
    let interceptor: ReloginInterceptor
    let client: FrigateClient

    @State private var phase: Phase = .loading

    private enum Phase {
        case loading
        case loaded(CachedEvent)
        case failed
    }

    var body: some View {
        switch phase {
        case .loading:
            RefStateView(style: .loading(message: "Loading event…"))
                .navigationTitle("Event")
                .navigationBarTitleDisplayMode(.inline)
                .task { await load() }
        case .loaded(let event):
            EventDetailScreen(
                event: event,
                snapshotURL: client.eventSnapshotURL(id: event.id),
                clipURL: client.eventClipURL(id: event.id)
            )
        case .failed:
            RefStateView(style: .error(
                title: "Event Unavailable",
                message: "This event couldn't be loaded. It may have been removed from the server."
            ))
            .navigationTitle("Event")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func load() async {
        do {
            let event = try await interceptor.execute { try await $0.event(id: eventID) }
            phase = .loaded(CachedEvent(from: event))
        } catch {
            phase = .failed
        }
    }
}
