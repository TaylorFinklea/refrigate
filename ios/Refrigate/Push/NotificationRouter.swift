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

    /// The camera a tapped notification should open when the alert carried no
    /// event id (a motion-only / pre-detection alert). Deep-linking to the
    /// camera beats tapping to nothing.
    var pendingCamera: String?

    /// When a pending target was set. Used to drop stale taps.
    private(set) var pendingAt: Date?

    init() {}

    /// Records the deep-link target from a tapped notification's payload. An
    /// `eventId` opens Event Detail; with no event id, the `camera` opens the
    /// camera. A payload with no `refrigate` object (or neither field) is ignored.
    func handleNotification(userInfo: [AnyHashable: Any]) {
        guard let payload = AlertPayload(userInfo: userInfo) else { return }
        if let eventID = payload.eventID {
            pendingEventID = eventID
            pendingCamera = nil
            pendingAt = Date()
        } else if let camera = payload.camera {
            pendingCamera = camera
            pendingEventID = nil
            pendingAt = Date()
        }
    }

    /// Clears any pending deep-link target. Called on sign-out so a tap
    /// recorded during a prior session can't navigate after the next sign-in.
    func clearPending() {
        pendingEventID = nil
        pendingCamera = nil
        pendingAt = nil
    }

    /// True when a deep-link target is pending and was recorded within
    /// `staleAfter`. Older values are dropped on read.
    var hasFreshPending: Bool {
        guard pendingEventID != nil || pendingCamera != nil else { return false }
        guard let pendingAt else { return true }
        return Date().timeIntervalSince(pendingAt) <= Self.staleAfter
    }
}
