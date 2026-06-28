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
}

private final class BundleToken {}
