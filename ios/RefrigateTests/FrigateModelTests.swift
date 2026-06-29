import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateModelTests {

    private func fixture(_ name: String) throws -> Data {
        let url = Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json")
        let resolved = try #require(url, "fixture \(name).json missing from test bundle")
        return try Data(contentsOf: resolved)
    }

    @Test func decodesConfigWithTwoCameras() throws {
        let data = try fixture("config")
        let decoder = JSONDecoder()
        let config = try decoder.decode(FrigateConfig.self, from: data)

        #expect(config.version == "0.14.0")
        #expect(config.cameras.count == 2)
        #expect(config.cameras.contains { $0.name == "front_door" })
        #expect(config.cameras.contains { $0.name == "backyard" })
        #expect(config.authEnabled == false)
    }

    @Test func cameraTracksAudioFlag() throws {
        let data = try fixture("config")
        let config = try JSONDecoder().decode(FrigateConfig.self, from: data)

        let backyard = try #require(config.cameras.first { $0.name == "backyard" })
        #expect(backyard.hasAudio == true)

        let frontDoor = try #require(config.cameras.first { $0.name == "front_door" })
        #expect(frontDoor.hasAudio == false)
    }

    @Test func decodesCameraGroupsSortedByOrder() throws {
        let json = """
        {
          "version": "0.14.0",
          "cameras": {
            "front_door": {"enabled": true, "name": "front_door"},
            "driveway": {"enabled": true, "name": "driveway"},
            "backyard": {"enabled": true, "name": "backyard"}
          },
          "camera_groups": {
            "outside": {"cameras": ["front_door", "driveway"], "icon": "LuCar", "order": 1},
            "yard": {"cameras": ["backyard"], "icon": "LuTrees", "order": 0}
          }
        }
        """
        let config = try JSONDecoder().decode(FrigateConfig.self, from: Data(json.utf8))

        // Sorted by order → yard (0) before outside (1).
        #expect(config.groups.map(\.name) == ["yard", "outside"])
        let outside = try #require(config.groups.first { $0.name == "outside" })
        #expect(outside.cameras == ["front_door", "driveway"])
    }

    @Test func configWithoutCameraGroupsHasNone() throws {
        let json = #"{"version": "0.14.0", "cameras": {"a": {"enabled": true, "name": "a"}}}"#
        let config = try JSONDecoder().decode(FrigateConfig.self, from: Data(json.utf8))
        #expect(config.groups.isEmpty)
    }

    @Test func decodesReviewItem() throws {
        let json = """
        [
          {
            "id": "1719500000.1-abc",
            "camera": "front_door",
            "start_time": 1719500000.0,
            "end_time": 1719500120.0,
            "severity": "alert",
            "thumb_path": "/media/frigate/clips/review/x.webp",
            "has_been_reviewed": false,
            "data": {"objects": ["person"], "zones": ["porch"], "audio": [], "detections": ["1719500000.123-evt"]}
          }
        ]
        """
        let items = try JSONDecoder().decode([ReviewItem].self, from: Data(json.utf8))
        let r = try #require(items.first)
        #expect(r.severity == .alert)
        #expect(r.camera == "front_door")
        #expect(r.objects == ["person"])
        #expect(r.zones == ["porch"])
        #expect(r.detectionIDs == ["1719500000.123-evt"])
        #expect(r.hasBeenReviewed == false)
        #expect(r.end != nil)
    }

    @Test func reviewItemToleratesMissingEndAndData() throws {
        // In-progress segment: no end_time, no data, unknown severity.
        let json = #"[{"id": "x", "camera": "yard", "start_time": 1719500000.0, "severity": "weird", "thumb_path": "p"}]"#
        let r = try #require(try JSONDecoder().decode([ReviewItem].self, from: Data(json.utf8)).first)
        #expect(r.end == nil)
        #expect(r.objects.isEmpty)
        #expect(r.severity == .detection) // unknown → detection
    }
}

private final class BundleToken {}
