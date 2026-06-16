import Foundation

/// A contiguous span of recorded footage (merged from Frigate's ~10s recording
/// segments). Drives the scrubber's footage cells + the list's no-footage gaps.
struct FootageSegment: Equatable, Sendable {
    let start: Date
    let end: Date
}

/// Turns raw `RecordingSegment`s into the `TimeScrubberModel` the filmstrip
/// renders. Pure + Sendable so it's unit-testable without a server.
enum FootageScrubberBuilder {
    /// Merges raw segments into contiguous footage spans, treating gaps within
    /// `gapThreshold` as continuous (Frigate emits ~10s segments, so a 60s
    /// threshold collapses thousands of segments into a handful of real spans).
    static func mergeSpans(_ recordings: [RecordingSegment], gapThreshold: TimeInterval = 60) -> [FootageSegment] {
        let sorted = recordings.sorted { $0.startTime < $1.startTime }
        var spans: [FootageSegment] = []
        for segment in sorted {
            if let last = spans.last, segment.startTime <= last.end.addingTimeInterval(gapThreshold) {
                if segment.endTime > last.end {
                    spans[spans.count - 1] = FootageSegment(start: last.start, end: segment.endTime)
                }
            } else {
                spans.append(FootageSegment(start: segment.startTime, end: segment.endTime))
            }
        }
        return spans
    }

    /// Builds the full-footage scrubber over `[windowStart, windowEnd]`: footage
    /// cells (weight = span seconds) interleaved with hatched gap cells, event
    /// ticks at their fractional positions, and the playhead at `now`.
    static func scrubber(
        recordings: [RecordingSegment],
        events: [TimelineEvent],
        windowStart: Date,
        windowEnd: Date,
        now: Date
    ) -> TimeScrubberModel {
        let total = windowEnd.timeIntervalSince(windowStart)
        guard total > 0 else { return MockTimelineData.degradedScrubber }

        var cells: [TimeScrubberModel.Cell] = []
        var id = 0
        var cursor = windowStart
        let epsilon: TimeInterval = 1
        for span in mergeSpans(recordings) {
            let start = max(span.start, windowStart)
            let end = min(span.end, windowEnd)
            guard end > start else { continue }
            if start > cursor.addingTimeInterval(epsilon) {
                cells.append(.init(id: id, weight: start.timeIntervalSince(cursor), isGap: true)); id += 1
            }
            cells.append(.init(id: id, weight: end.timeIntervalSince(start), isGap: false)); id += 1
            cursor = end
        }
        if windowEnd > cursor.addingTimeInterval(epsilon) {
            cells.append(.init(id: id, weight: windowEnd.timeIntervalSince(cursor), isGap: true)); id += 1
        }

        let ticks: [TimeScrubberModel.Tick] = events.enumerated().compactMap { index, event in
            let fraction = event.start.timeIntervalSince(windowStart) / total
            guard fraction >= 0, fraction <= 1 else { return nil }
            return .init(id: index, fraction: fraction, detectionClass: event.detectionClass)
        }

        let playhead = min(max(now.timeIntervalSince(windowStart) / total, 0), 1)
        return TimeScrubberModel(
            cells: cells,
            ticks: ticks,
            playheadFraction: playhead,
            playheadIsLive: true,
            hourLabels: hourLabels(windowStart: windowStart, windowEnd: windowEnd),
            nowLabel: "NOW"
        )
    }

    /// ~4 evenly-spaced hour labels across the window (e.g. "6 AM", "12 PM").
    static func hourLabels(windowStart: Date, windowEnd: Date, count: Int = 4) -> [String] {
        let total = windowEnd.timeIntervalSince(windowStart)
        guard total > 0, count > 1 else { return [] }
        let style = Date.FormatStyle.dateTime.hour()
        return (0..<count).map { index in
            let fraction = Double(index) / Double(count - 1)
            return windowStart.addingTimeInterval(total * fraction).formatted(style)
        }
    }
}
