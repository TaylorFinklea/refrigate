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

    @Test func ignoresPayloadWithoutEventID() {
        let router = NotificationRouter()
        router.handleNotification(userInfo: [
            "refrigate": ["camera": "front_door"] as [String: Any],
        ])
        #expect(router.pendingEventID == nil)
    }

    @Test func ignoresNonRefrigateNotification() {
        let router = NotificationRouter()
        router.handleNotification(userInfo: ["aps": ["alert": "hello"]])
        #expect(router.pendingEventID == nil)
    }
}
