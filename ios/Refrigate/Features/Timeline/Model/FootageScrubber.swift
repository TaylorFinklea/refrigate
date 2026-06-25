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
            if let last = spans.last, segment.startTime < last.end.addingTimeInterval(gapThreshold) {
                if segment.endTime > last.end {
                    spans[spans.count - 1] = FootageSegment(start: last.start, end: segment.endTime)
                }
            } else {
                spans.append(FootageSegment(start: segment.startTime, end: segment.endTime))
            }
        }
        return spans
    }

    /// Builds the full-footage scrubber over `[windowStart, windowEnd]` from raw
    /// recordings (merges first). Convenience over `windowed`.
    static func scrubber(
        recordings: [RecordingSegment],
        events: [TimelineEvent],
        windowStart: Date,
        windowEnd: Date,
        now: Date
    ) -> TimeScrubberModel {
        windowed(spans: mergeSpans(recordings), events: events,
                 viewStart: windowStart, viewEnd: windowEnd, now: now)
    }

    /// Renders a `[viewStart, viewEnd]` window from PRE-MERGED footage spans:
    /// footage cells (weight = span seconds) interleaved with hatched gap cells,
    /// event ticks at their fractional positions, and the playhead at `now`.
    /// Cheap (iterates the few merged spans), so the zoomable scrubber can call
    /// it on every pan/pinch without re-merging thousands of raw segments.
    static func windowed(
        spans: [FootageSegment],
        events: [TimelineEvent],
        viewStart: Date,
        viewEnd: Date,
        now: Date
    ) -> TimeScrubberModel {
        let total = viewEnd.timeIntervalSince(viewStart)
        guard total > 0 else { return MockTimelineData.degradedScrubber }

        var cells: [TimeScrubberModel.Cell] = []
        var id = 0
        var cursor = viewStart
        let epsilon: TimeInterval = 1
        for span in spans {
            let start = max(span.start, viewStart)
            let end = min(span.end, viewEnd)
            guard end > start else { continue }
            if start > cursor.addingTimeInterval(epsilon) {
                cells.append(.init(id: id, weight: start.timeIntervalSince(cursor), isGap: true)); id += 1
            }
            cells.append(.init(id: id, weight: end.timeIntervalSince(start), isGap: false)); id += 1
            cursor = end
        }
        if viewEnd > cursor.addingTimeInterval(epsilon) {
            cells.append(.init(id: id, weight: viewEnd.timeIntervalSince(cursor), isGap: true)); id += 1
        }

        let rawTicks: [TimeScrubberModel.Tick] = events.compactMap { event in
            let fraction = event.start.timeIntervalSince(viewStart) / total
            guard fraction >= 0, fraction <= 1 else { return nil }
            return .init(id: event.id.hashValue, fraction: fraction, detectionClass: event.detectionClass)
        }
        let ticks = clusterTicks(rawTicks)

        // The playhead/NOW only shows when `now` falls inside the window.
        let nowInWindow = now >= viewStart && now <= viewEnd
        let playhead = nowInWindow ? min(max(now.timeIntervalSince(viewStart) / total, 0), 1) : 0
        return TimeScrubberModel(
            cells: cells,
            ticks: ticks,
            playheadFraction: playhead,
            playheadIsLive: nowInWindow,
            hourLabels: hourLabels(windowStart: viewStart, windowEnd: viewEnd),
            nowLabel: nowInWindow ? "NOW" : nil
        )
    }

    /// Collapses detection ticks sitting closer than `minGap` (fraction of the
    /// window) to the previously-kept tick, so a burst of nearby events renders as
    /// separated marks instead of an overlapping smear. Keeps the earliest of each
    /// cluster (input is pre-sorted by fraction).
    static func clusterTicks(_ ticks: [TimeScrubberModel.Tick], minGap: Double = 0.02) -> [TimeScrubberModel.Tick] {
        let sorted = ticks.sorted { $0.fraction < $1.fraction }
        var kept: [TimeScrubberModel.Tick] = []
        for tick in sorted where kept.last.map({ tick.fraction - $0.fraction >= minGap }) ?? true {
            kept.append(tick)
        }
        return kept
    }

    /// `count` hour labels across the window (e.g. "6 AM", "12 PM"). Positions are
    /// `index/count`, NOT `index/(count-1)`: the scrubber's ruler row appends a
    /// trailing "NOW" marker, so labels + NOW are distributed across `count` equal
    /// slots (label `k` at `k/count`, NOW at the final slot). Using `count-1` here
    /// would push every label one slot right of its real time, misaligning the
    /// ruler with the filmstrip cells.
    static func hourLabels(windowStart: Date, windowEnd: Date, count: Int = 4) -> [String] {
        let total = windowEnd.timeIntervalSince(windowStart)
        guard total > 0, count > 1 else { return [] }
        // Sub-hour-resolution windows would print duplicate "6 AM, 6 AM" labels;
        // add the minute once the per-label step drops below an hour.
        let step = total / Double(count)
        let style = step < 3600 ? Date.FormatStyle.dateTime.hour().minute()
                                : Date.FormatStyle.dateTime.hour()
        return (0..<count).map { index in
            let fraction = Double(index) / Double(count)
            return windowStart.addingTimeInterval(total * fraction).formatted(style)
        }
    }
}
