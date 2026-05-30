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
        case failed(String)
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
        case .failed(let message):
            RefStateView(style: .error(
                title: "Event Unavailable",
                message: message,
                retry: {
                    phase = .loading
                    Task { await load() }
                }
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
            phase = .failed(failureMessage(for: error))
        }
    }

    /// Maps the underlying FrigateError into copy that explains what the
    /// user can do next. The generic "this event couldn't be loaded"
    /// previous message hid the difference between "the event is gone"
    /// (don't retry, it'll never work) and "the network blipped" (retry).
    private func failureMessage(for error: Error) -> String {
        if let frigate = error as? FrigateError {
            switch frigate {
            case .notFound:
                return "This event no longer exists on the server. Frigate may have pruned it from history."
            case .unauthorized:
                return "Frigate rejected the saved credentials. Sign out and re-enter them in Settings."
            case .transport:
                return "Couldn't reach Frigate. Check your network."
            case .http(let status, _):
                return "Frigate returned HTTP \(status)."
            case .invalidURL:
                return "Server URL is invalid — fix it in Settings."
            case .decoding:
                return "Frigate returned an unexpected response."
            }
        }
        return error.localizedDescription
    }
}
