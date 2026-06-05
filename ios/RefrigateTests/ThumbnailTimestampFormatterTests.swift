import Foundation
import Testing
@testable import Refrigate

@Suite struct ThumbnailTimestampFormatterTests {
    @Test func compactTextShowsNowForFreshThumbnails() {
        let now = Date(timeIntervalSince1970: 1_000)
        let updatedAt = now.addingTimeInterval(-45)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "Now")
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

    @Test func compactTextShowsWholeDays() {
        let now = Date(timeIntervalSince1970: 700_000)
        let updatedAt = now.addingTimeInterval(-172_800)

        #expect(ThumbnailTimestampFormatter.compactText(for: updatedAt, now: now) == "2d")
    }
}
