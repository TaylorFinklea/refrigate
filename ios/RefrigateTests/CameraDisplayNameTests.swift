import Testing
@testable import Refrigate

@Suite struct CameraDisplayNameTests {
    private func camera(named name: String) -> Camera {
        Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)
    }

    @Test func splitsTrailingDigits() {
        #expect(camera(named: "frontdoor01").displayName == "Frontdoor 01")
        #expect(camera(named: "cam1").displayName == "Cam 1")
    }

    @Test func replacesUnderscoresWithSpaces() {
        #expect(camera(named: "front_door").displayName == "Front Door")
    }

    @Test func replacesHyphensWithSpaces() {
        #expect(camera(named: "front-door-03").displayName == "Front Door 03")
    }

    @Test func preservesAlreadyTitleCasedNames() {
        #expect(camera(named: "Driveway").displayName == "Driveway")
    }

    @Test func handlesMixedSeparatorsAndNumbers() {
        #expect(camera(named: "north_grass_2").displayName == "North Grass 2")
        #expect(camera(named: "main-garage10").displayName == "Main Garage 10")
    }

    @Test func leavesAllDigitsAndEmptyStringsAlone() {
        #expect(camera(named: "").displayName == "")
        #expect(camera(named: "01").displayName == "01")
    }
}
