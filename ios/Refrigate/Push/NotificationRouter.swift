import Foundation
import Observation

/// Carries the deep-link target produced by tapping a notification. The
/// `AppDelegate` writes `pendingEventID`; `RootView` observes it, switches to
/// the Events tab, pushes Event Detail, and clears it.
@Observable
@MainActor
final class NotificationRouter {
    static let shared = NotificationRouter()

    /// The event a tapped notification should open. `RootView` consumes and
    /// clears this; nil means nothing pending.
    var pendingEventID: String?

    init() {}

    /// Records the deep-link target from a tapped notification's payload. A
    /// payload with no `refrigate` object or no `eventId` is ignored.
    func handleNotification(userInfo: [AnyHashable: Any]) {
        guard let payload = AlertPayload(userInfo: userInfo),
              let eventID = payload.eventID else {
            return
        }
        pendingEventID = eventID
    }
}
