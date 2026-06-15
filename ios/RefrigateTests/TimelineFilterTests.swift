import Testing
import Foundation
@testable import Refrigate

@Suite struct TimelineFilterTests {

    private func event(id: String, _ klass: DetectionClass, camera: String) -> TimelineEvent {
        TimelineEvent(id: id, detectionClass: klass, label: "X", score: 0.9, camera: camera,
                      zone: "Z", start: Date(), duration: 5, plate: nil, recognizedFace: nil, hasClip: true)
    }

    @Test func emptyFilterIsInactiveAndMatchesAll() {
        let filter = TimelineFilter()
        #expect(!filter.isActive)
        #expect(filter.activeCount == 0)
        #expect(filter.matches(event(id: "1", .person, camera: "Front Door")))
    }

    @Test func classFilterKeepsOnlyThatLane() {
        var filter = TimelineFilter()
        filter.detectionClass = .vehicle
        #expect(filter.isActive)
        #expect(filter.activeCount == 1)
        #expect(filter.matches(event(id: "1", .vehicle, camera: "Driveway")))
        #expect(!filter.matches(event(id: "2", .person, camera: "Driveway")))
    }

    @Test func cameraFilterKeepsOnlySelectedCameras() {
        var filter = TimelineFilter()
        filter.cameras = ["Driveway"]
        #expect(filter.matches(event(id: "1", .person, camera: "Driveway")))
        #expect(!filter.matches(event(id: "2", .person, camera: "Front Door")))
    }

    @Test func combinedFacetsActiveCountIsTwo() {
        var filter = TimelineFilter()
        filter.detectionClass = .animal
        filter.cameras = ["Backyard"]
        #expect(filter.activeCount == 2)
        #expect(filter.matches(event(id: "1", .animal, camera: "Backyard")))
        #expect(!filter.matches(event(id: "2", .animal, camera: "Front Door")))
        #expect(!filter.matches(event(id: "3", .person, camera: "Backyard")))
    }

    @Test func applyDropsGapsWhenActiveAndKeepsThemOtherwise() {
        let entries: [TimelineEntry] = [
            .event(event(id: "1", .person, camera: "Front Door")),
            .gap(FootageGap(id: "g", newer: Date(), older: Date())),
            .event(event(id: "2", .vehicle, camera: "Driveway")),
        ]
        // Inactive → unchanged (gap preserved).
        #expect(TimelineFilter().apply(to: entries).count == 3)
        // Active → gaps dropped, only matching events kept.
        var filter = TimelineFilter()
        filter.detectionClass = .person
        let filtered = filter.apply(to: entries)
        #expect(filtered.count == 1)
        #expect(filtered.first?.id == "event-1")
    }
}
