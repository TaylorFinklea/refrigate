import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateEventTests {

    private func fixture() throws -> Data {
        let url = Bundle(for: BundleToken.self).url(forResource: "events", withExtension: "json")
        return try Data(contentsOf: #require(url, "events.json missing from test bundle"))
    }

    @Test func decodesEventArray() throws {
        let events = try JSONDecoder().decode([FrigateEvent].self, from: fixture())
        #expect(events.count == 2)
    }

    @Test func decodesCompleteEvent() throws {
        let events = try JSONDecoder().decode([FrigateEvent].self, from: fixture())
        let event = try #require(events.first { $0.id == "1715900000.123456-abc123" })

        #expect(event.camera == "front_door")
        #expect(event.label == "person")
        #expect(event.subLabel == "delivery")
        #expect(event.score == 0.87)
        #expect(event.hasClip == true)
        #expect(event.hasSnapshot == true)
        #expect(event.zones == ["yard", "driveway"])
        #expect(event.startTime == Date(timeIntervalSince1970: 1715900000.123))
        #expect(event.endTime == Date(timeIntervalSince1970: 1715900008.456))
    }

    @Test func decodesInProgressEventWithScoreFallback() throws {
        let events = try JSONDecoder().decode([FrigateEvent].self, from: fixture())
        let event = try #require(events.first { $0.id == "1715900100.000000-def456" })

        #expect(event.subLabel == nil)
        #expect(event.endTime == nil)
        #expect(event.zones.isEmpty)
        #expect(event.score == 0.62)
    }
}

private final class BundleToken {}
