import Testing
import Foundation
@testable import Refrigate

@MainActor
@Suite struct NotificationRouterTests {
    @Test func tapSetsPendingEventID() {
        let router = NotificationRouter()
        router.handleNotification(userInfo: [
            "refrigate": ["eventId": "e1", "camera": "front_door"] as [String: Any],
        ])
        #expect(router.pendingEventID == "e1")
    }

    @Test func noEventIDDeepLinksToCamera() {
        // A motion-only / pre-detection alert carries a camera but no eventId.
        // Rather than tapping to nothing, it should deep-link to the camera.
        let router = NotificationRouter()
        router.handleNotification(userInfo: [
            "refrigate": ["camera": "front_door"] as [String: Any],
        ])
        #expect(router.pendingEventID == nil)
        #expect(router.pendingCamera == "front_door")
        #expect(router.hasFreshPending)
    }

    @Test func eventIDTakesPrecedenceOverCamera() {
        let router = NotificationRouter()
        router.handleNotification(userInfo: [
            "refrigate": ["eventId": "e1", "camera": "front_door"] as [String: Any],
        ])
        #expect(router.pendingEventID == "e1")
        #expect(router.pendingCamera == nil)
    }

    @Test func clearPendingClearsCamera() {
        let router = NotificationRouter()
        router.handleNotification(userInfo: ["refrigate": ["camera": "front_door"] as [String: Any]])
        router.clearPending()
        #expect(router.pendingCamera == nil)
        #expect(!router.hasFreshPending)
    }

    @Test func ignoresNonRefrigateNotification() {
        let router = NotificationRouter()
        router.handleNotification(userInfo: ["aps": ["alert": "hello"]])
        #expect(router.pendingEventID == nil)
        #expect(router.pendingCamera == nil)
    }
}
