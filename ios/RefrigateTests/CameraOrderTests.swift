import Foundation
import Testing
@testable import Refrigate

@Suite struct CameraOrderTests {
    @Test func storedValueFallsBackToServerOrder() {
        let cameras = [camera("front"), camera("back")]
        let order = CameraOrder.storedValue("not json")

        #expect(order.ordered(cameras).map(\.name) == ["front", "back"])
    }

    @Test func storedOrderSortsKnownNamesAndAppendsNewCameras() {
        let cameras = [camera("front"), camera("back"), camera("garage")]
        let order = CameraOrder(names: ["garage", "front"])

        #expect(order.ordered(cameras).map(\.name) == ["garage", "front", "back"])
    }

    @Test func encodedOrderRoundTrips() {
        let cameras = [camera("front"), camera("back"), camera("garage")]
        let rawValue = CameraOrder(names: ["garage", "back", "front"]).rawValue

        let order = CameraOrder.storedValue(rawValue)

        #expect(order.ordered(cameras).map(\.name) == ["garage", "back", "front"])
    }

    @Test func movingCamerasPersistsNamesInNewOrder() {
        let cameras = [camera("front"), camera("back"), camera("garage")]
        let order = CameraOrder.empty.moving(cameras, fromOffsets: IndexSet(integer: 2), toOffset: 0)

        #expect(order.ordered(cameras).map(\.name) == ["garage", "front", "back"])
    }

    private func camera(_ name: String) -> Camera {
        Camera(name: name, enabled: true, trackedObjects: [], hasAudio: false)
    }
}
