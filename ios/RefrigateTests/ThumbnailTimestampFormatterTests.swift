import Foundation
import Testing
@testable import Refrigate

@Suite struct ThumbnailTimestampFormatterTests {
    @Test func compactTextShowsElapsedSecondsForFreshThumbnails() {
        let now = Date(timeIntervalSince1970: 1_000)
        let updatedAt = now.addingTimeInterval(-45)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "45s")
    }

    @Test func compactTextShowsWholeMinutes() {
        let now = Date(timeIntervalSince1970: 1_000)
        let updatedAt = now.addingTimeInterval(-125)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "2m")
    }

    @Test func compactTextShowsWholeHours() {
        let now = Date(timeIntervalSince1970: 10_000)
        let updatedAt = now.addingTimeInterval(-7_500)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "2h")
    }

    @Test func compactTextShowsTwentyFourHoursAtBoundary() {
        let now = Date(timeIntervalSince1970: 700_000)
        let updatedAt = now.addingTimeInterval(-86_400)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "24h")
    }

    @Test func compactTextShowsLongAgoAfterTwentyFourHours() {
        let now = Date(timeIntervalSince1970: 700_000)
        let updatedAt = now.addingTimeInterval(-86_401)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "Long ago")
    }
}
