import Testing
import Foundation
@testable import Refrigate

@Suite struct AlertPayloadTests {
    private func userInfo(_ refrigate: [String: Any]) -> [AnyHashable: Any] {
        ["aps": ["alert": ["title": "Person", "body": "person in driveway"]],
         "refrigate": refrigate]
    }

    @Test func parsesFullPayload() {
        let payload = AlertPayload(userInfo: userInfo([
            "reviewId": "r1",
            "camera": "front_door",
            "eventId": "e1",
            "imageURL": "https://n/snapshot/r1?t=abc",
        ]))
        #expect(payload?.reviewID == "r1")
        #expect(payload?.camera == "front_door")
        #expect(payload?.eventID == "e1")
        #expect(payload?.imageURL == URL(string: "https://n/snapshot/r1?t=abc"))
    }

    @Test func imageURLIsNilWhenAbsent() {
        let payload = AlertPayload(userInfo: userInfo([
            "reviewId": "r2", "camera": "backyard", "eventId": "e2",
        ]))
        #expect(payload != nil)
        #expect(payload?.imageURL == nil)
    }

    @Test func returnsNilWithoutRefrigateObject() {
        let payload = AlertPayload(userInfo: ["aps": ["alert": "hello"]])
        #expect(payload == nil)
    }

    @Test func toleratesMissingFields() {
        let payload = AlertPayload(userInfo: userInfo(["eventId": "only-event"]))
        #expect(payload?.eventID == "only-event")
        #expect(payload?.camera == nil)
        #expect(payload?.reviewID == nil)
    }
}
