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
        // Older Frigate puts the confidence at the top level as `score`.
        #expect(event.score == 0.62)
    }

    @Test func decodesScoreFromNestedDataWhenTopLevelAbsent() throws {
        // Modern Frigate (0.13+) nests detection confidence in `data{}` and no
        // longer populates the deprecated top-level columns. Decoding only the
        // top level returned 0 — the bug this fixes.
        let json = Data(#"""
        [{ "id": "x", "camera": "cam", "label": "person", "start_time": 1,
           "data": { "top_score": 0.73, "score": 0.71 } }]
        """#.utf8)
        let event = try #require(try JSONDecoder().decode([FrigateEvent].self, from: json).first)
        #expect(event.score == 0.73)
    }

    @Test func malformedNonObjectDataDoesNotAbortDecode() throws {
        // A `data` field of an unexpected shape (Frigate never emits this, but a
        // proxy or future build might) must not throw and drop the whole batch —
        // fall back to the top-level score.
        let json = Data(#"""
        [{ "id": "x", "camera": "cam", "label": "person", "start_time": 1,
           "score": 0.5, "data": "unexpected" }]
        """#.utf8)
        let event = try #require(try JSONDecoder().decode([FrigateEvent].self, from: json).first)
        #expect(event.score == 0.5)
    }

    @Test func prefersNestedDataTopScoreOverDeprecatedTopLevel() throws {
        // When both are present the nested `data.top_score` is authoritative;
        // the top-level column is deprecated and may be stale.
        let json = Data(#"""
        [{ "id": "x", "camera": "cam", "label": "person", "start_time": 1,
           "top_score": 0.10, "data": { "top_score": 0.90, "score": 0.88 } }]
        """#.utf8)
        let event = try #require(try JSONDecoder().decode([FrigateEvent].self, from: json).first)
        #expect(event.score == 0.90)
    }
}

private final class BundleToken {}
