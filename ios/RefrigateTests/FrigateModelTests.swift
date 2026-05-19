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
}

private final class BundleToken {}
