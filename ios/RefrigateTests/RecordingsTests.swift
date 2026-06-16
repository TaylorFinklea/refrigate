import Testing
import Foundation
@testable import Refrigate

@Suite struct RecordingsTests {

    // MARK: - RecordingSegment decoding

    @Test func decodesFrigateRecordingJSON() throws {
        let json = """
        [{"id":123,"start_time":1700000000.0,"end_time":1700000010.5,"duration":10.5,"motion":12,"objects":3}]
        """.data(using: .utf8)!
        let segments = try JSONDecoder().decode([RecordingSegment].self, from: json)
        #expect(segments.count == 1)
        #expect(segments[0].startTime == Date(timeIntervalSince1970: 1700000000))
        #expect(segments[0].endTime == Date(timeIntervalSince1970: 1700000010.5))
        #expect(segments[0].duration == 10.5)
    }

    @Test func durationFallsBackToSpanWhenMissing() throws {
        let json = """
        [{"start_time":1700000000.0,"end_time":1700000010.0}]
        """.data(using: .utf8)!
        let segments = try JSONDecoder().decode([RecordingSegment].self, from: json)
        #expect(segments[0].duration == 10)
    }

    // MARK: - mergeSpans

    private func seg(_ start: TimeInterval, _ end: TimeInterval) -> RecordingSegment {
        RecordingSegment(startTime: Date(timeIntervalSince1970: start), endTime: Date(timeIntervalSince1970: end))
    }

    @Test func contiguousSegmentsMergeIntoOneSpan() {
        // Three back-to-back 10s segments → one 30s span.
        let spans = FootageScrubberBuilder.mergeSpans([seg(0, 10), seg(10, 20), seg(20, 30)])
        #expect(spans.count == 1)
        #expect(spans[0].start == Date(timeIntervalSince1970: 0))
        #expect(spans[0].end == Date(timeIntervalSince1970: 30))
    }

    @Test func largeGapSplitsSpans() {
        // A 10-minute gap (> 60s threshold) splits into two spans.
        let spans = FootageScrubberBuilder.mergeSpans([seg(0, 10), seg(610, 620)])
        #expect(spans.count == 2)
    }

    @Test func smallGapsBelowThresholdAreBridged() {
        // 30s gap < 60s threshold → bridged into one span.
        let spans = FootageScrubberBuilder.mergeSpans([seg(0, 10), seg(40, 50)])
        #expect(spans.count == 1)
        #expect(spans[0].end == Date(timeIntervalSince1970: 50))
    }

    @Test func gapExactlyThresholdSplitsSpans() {
        // A gap of exactly 60s is NOT continuous (threshold is exclusive), so a
        // segment starting precisely 60s after the prior span's end opens a new
        // span rather than being swallowed as footage.
        let spans = FootageScrubberBuilder.mergeSpans([seg(0, 10), seg(70, 80)])
        #expect(spans.count == 2)
    }

    // MARK: - scrubber builder

    @Test func scrubberBuildsFootageAndGapCells() {
        let windowStart = Date(timeIntervalSince1970: 0)
        let now = Date(timeIntervalSince1970: 1000)
        // Footage 0–300, then a gap, then footage 600–900 → footage, gap, footage, trailing gap.
        let model = FootageScrubberBuilder.scrubber(
            recordings: [seg(0, 300), seg(600, 900)],
            events: [],
            windowStart: windowStart, windowEnd: now, now: now
        )
        #expect(model.cells.filter { !$0.isGap }.count == 2) // two footage spans
        #expect(model.cells.contains { $0.isGap })            // at least one gap cell
        #expect(model.playheadIsLive)
        #expect(model.playheadFraction == 1.0)                // now == windowEnd
    }

    @Test func scrubberPlacesEventTicksByFraction() {
        let windowStart = Date(timeIntervalSince1970: 0)
        let now = Date(timeIntervalSince1970: 1000)
        let event = TimelineEvent(id: "e", detectionClass: .person, label: "P", score: 0.9,
                                  camera: "C", zone: "Z", start: Date(timeIntervalSince1970: 250),
                                  duration: 5, plate: nil, recognizedFace: nil, hasClip: true)
        let model = FootageScrubberBuilder.scrubber(
            recordings: [seg(0, 1000)], events: [event],
            windowStart: windowStart, windowEnd: now, now: now
        )
        #expect(model.ticks.count == 1)
        #expect(abs(model.ticks[0].fraction - 0.25) < 0.001)
    }

    @MainActor @Test func degradedScrubberPlacesTickForSingleEvent() {
        // One event (zero span) must still produce a tick — the clamp prevents a
        // divide-by-zero from silently dropping every tick.
        let event = TimelineEvent(id: "e", detectionClass: .person, label: "P", score: 0.9,
                                  camera: "C", zone: "Z", start: Date(timeIntervalSince1970: 100),
                                  duration: 5, plate: nil, recognizedFace: nil, hasClip: true)
        let model = TimelineViewModel.degradedScrubber(from: [event])
        #expect(model.ticks.count == 1)
        #expect(model.cells.isEmpty)
    }

    // MARK: - URL construction

    @Test func recordingURLsUseUnixSecondPaths() {
        let client = FrigateClient(http: FrigateHTTPClient(
            baseURL: URL(string: "https://frig.example.com")!, session: URLSession.shared))
        let start = Date(timeIntervalSince1970: 1700000000)
        let end = Date(timeIntervalSince1970: 1700003600)
        let vod = client.recordingVODURL(camera: "front_door", start: start, end: end)
        #expect(vod.absoluteString == "https://frig.example.com/vod/front_door/start/1700000000/end/1700003600/index.m3u8")
        let clip = client.recordingClipURL(camera: "front_door", start: start, end: end)
        #expect(clip.absoluteString == "https://frig.example.com/api/front_door/start/1700000000/end/1700003600/clip.mp4")
    }
}
