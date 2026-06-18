import Foundation
import Testing
@testable import Refrigate

@Suite struct CameraTimelineTests {
    @Test func cameraDetailModeDefaultsToLive() {
        // Tapping a camera lands on the big live view; an explicit choice persists.
        #expect(CameraDetailMode.persisted(rawValue: nil) == .live)
        #expect(CameraDetailMode.persisted(rawValue: "timeline") == .timeline)
        #expect(CameraDetailMode.persisted(rawValue: "bogus") == .live)
    }

    @Test func currentDayScopeUsesLocalCalendarAndNearNowPlayhead() throws {
        let calendar = utcCalendar()
        let now = try date("2026-06-07T15:45:10Z")
        let expectedStart = try date("2026-06-07T00:00:00Z")
        let expectedEnd = try date("2026-06-08T00:00:00Z")

        let scope = TimelineDayScope(containing: now, calendar: calendar)

        #expect(scope.start == expectedStart)
        #expect(scope.end == expectedEnd)
        #expect(scope.initialPlayhead(near: now) == now)
    }

    @Test func dayScopeCanMoveForwardAndBack() throws {
        let calendar = utcCalendar()
        let scope = TimelineDayScope(containing: try date("2026-06-07T15:45:10Z"), calendar: calendar)
        let expectedPrevious = try date("2026-06-06T00:00:00Z")
        let expectedNext = try date("2026-06-08T00:00:00Z")

        #expect(scope.advanced(by: -1, calendar: calendar).start == expectedPrevious)
        #expect(scope.advanced(by: 1, calendar: calendar).start == expectedNext)
    }

    @Test func previewRangeUsesExactShortJump() {
        let planner = TimelinePreviewRangePlanner(maxDuration: 60)
        let start = Date(timeIntervalSince1970: 100)
        let end = Date(timeIntervalSince1970: 145)

        let range = planner.range(from: start, to: end)

        #expect(range.start == start)
        #expect(range.end == end)
        #expect(range.isCapped == false)
    }

    @Test func previewRangeCapsLongForwardJumpNearDestination() {
        let planner = TimelinePreviewRangePlanner(maxDuration: 60)

        let range = planner.range(
            from: Date(timeIntervalSince1970: 100),
            to: Date(timeIntervalSince1970: 250)
        )

        #expect(range.start == Date(timeIntervalSince1970: 190))
        #expect(range.end == Date(timeIntervalSince1970: 250))
        #expect(range.isCapped)
    }

    @Test func previewRangeCapsLongBackwardJumpNearDestination() {
        let planner = TimelinePreviewRangePlanner(maxDuration: 60)

        let range = planner.range(
            from: Date(timeIntervalSince1970: 250),
            to: Date(timeIntervalSince1970: 100)
        )

        #expect(range.start == Date(timeIntervalSince1970: 100))
        #expect(range.end == Date(timeIntervalSince1970: 160))
        #expect(range.isCapped)
    }

    @Test func formatProbeFallsBackFromPreferredAndReportsSuccess() {
        var attempts: [TimelinePreviewFormat] = []
        let result = TimelinePreviewFormatProbe(preferred: .mp4).resolve { format in
            attempts.append(format)
            return format == .gif
        }

        #expect(attempts == [.mp4, .gif])
        #expect(result == .available(.gif))
    }

    @Test func formatProbeReportsUnavailableWhenBothFormatsFail() {
        let result = TimelinePreviewFormatProbe(preferred: .gif).resolve { _ in false }

        #expect(result == .unavailable)
    }

    @Test func eventMarkersFilterToSelectedCameraAndDay() throws {
        let calendar = utcCalendar()
        let scope = TimelineDayScope(containing: try date("2026-06-07T12:00:00Z"), calendar: calendar)
        let events = [
            TimelineEventSource(
                id: "same-day",
                camera: "front_door",
                label: "person",
                subLabel: "porch",
                startTime: try date("2026-06-07T08:00:00Z"),
                endTime: try date("2026-06-07T08:01:00Z")
            ),
            TimelineEventSource(
                id: "other-camera",
                camera: "backyard",
                label: "dog",
                subLabel: nil,
                startTime: try date("2026-06-07T09:00:00Z"),
                endTime: try date("2026-06-07T09:01:00Z")
            ),
            TimelineEventSource(
                id: "outside-day",
                camera: "front_door",
                label: "car",
                subLabel: nil,
                startTime: try date("2026-06-06T23:00:00Z"),
                endTime: try date("2026-06-06T23:01:00Z")
            )
        ]

        let markers = TimelineEventMarkerBuilder.markers(
            for: "front_door",
            in: scope,
            events: events
        )

        #expect(markers.map(\.id) == ["same-day"])
        #expect(markers.first?.title == "Person")
        #expect(markers.first?.subtitle == "porch")
    }

    private func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func date(_ value: String) throws -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return try #require(formatter.date(from: value))
    }
}
