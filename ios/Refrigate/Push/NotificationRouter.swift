import Foundation
import Observation

/// Carries the deep-link target produced by tapping a notification. The
/// `AppDelegate` writes `pendingEventID`; `RootView` observes it, switches to
/// the Events tab, pushes Event Detail, and clears it.
@Observable
@MainActor
final class NotificationRouter {
    static let shared = NotificationRouter()

    /// Pending deep-link targets older than this are dropped instead of
    /// navigating, so a stale notification tap from a previous sign-in
    /// can't hijack a later session.
    static let staleAfter: TimeInterval = 60

    /// The event a tapped notification should open. `RootView` consumes and
    /// clears this; nil means nothing pending.
    var pendingEventID: String?

    /// When `pendingEventID` was set. Used to drop stale taps.
    private(set) var pendingAt: Date?

    init() {}

    /// Records the deep-link target from a tapped notification's payload. A
    /// payload with no `refrigate` object or no `eventId` is ignored.
    func handleNotification(userInfo: [AnyHashable: Any]) {
        guard let payload = AlertPayload(userInfo: userInfo),
              let eventID = payload.eventID else {
            return
        }
        pendingEventID = eventID
        pendingAt = Date()
    }

    /// Clears any pending deep-link target. Called on sign-out so a tap
    /// recorded during a prior session can't navigate after the next sign-in.
    func clearPending() {
        pendingEventID = nil
        pendingAt = nil
    }

    /// True when `pendingEventID` is set and was recorded within
    /// `staleAfter`. Older values are dropped on read.
    var hasFreshPending: Bool {
        guard let pendingAt else { return pendingEventID != nil }
        return Date().timeIntervalSince(pendingAt) <= Self.staleAfter
    }
}
