import Testing
import Foundation
@testable import Refrigate

@Suite struct EventFilterTests {

    @Test func emptyFilterHasNoActiveCount() {
        let filter = EventFilter()
        #expect(filter.activeCount == 0)
        #expect(filter.cameras.isEmpty)
        #expect(filter.labels.isEmpty)
        #expect(filter.range == .all)
    }

    @Test func activeCountReflectsSetFiltersAndRange() {
        var filter = EventFilter()
        filter.cameras = ["front_door"]
        filter.labels = ["person", "car"]
        filter.range = .last24h
        // cameras set (1) + labels set (1) + non-.all range (1) = 3
        #expect(filter.activeCount == 3)
    }

    @Test func timeRangeCutoffOrdering() {
        let now = Date()
        #expect(TimeRange.lastHour.cutoff(from: now) < now)
        #expect(TimeRange.lastHour.cutoff(from: now) > TimeRange.last24h.cutoff(from: now))
        #expect(TimeRange.last24h.cutoff(from: now) > TimeRange.last7d.cutoff(from: now))
        #expect(TimeRange.all.cutoff(from: now) == Date.distantPast)
    }
}
