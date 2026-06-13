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

    @Test func availableLabelsUnionsTrackedObjectsSortedAndDeduped() {
        let cameras = [
            Camera(name: "front_door", enabled: true, trackedObjects: ["person", "package"], hasAudio: false),
            Camera(name: "driveway", enabled: true, trackedObjects: ["car", "person", "license_plate"], hasAudio: false),
        ]
        // The real tracked labels — including ones the old hardcoded list never had
        // (package, license_plate) — must all appear, de-duplicated and sorted.
        #expect(EventFilter.availableLabels(cameras: cameras) == ["car", "license_plate", "package", "person"])
    }

    @Test func availableLabelsKeepsAlreadySelectedLabelReachable() {
        // A label the user already filtered on must stay selectable even if no
        // current camera advertises it (camera disabled/removed since selection).
        let cameras = [Camera(name: "cam", enabled: true, trackedObjects: ["person"], hasAudio: false)]
        #expect(EventFilter.availableLabels(cameras: cameras, including: ["bird"]) == ["bird", "person"])
    }

    @Test func availableLabelsIsEmptyWithNoCamerasOrExtras() {
        #expect(EventFilter.availableLabels(cameras: []).isEmpty)
    }
}
