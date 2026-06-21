import Foundation

struct FrigateConfig: Equatable, Sendable {
    let version: String
    let cameras: [Camera]
    let authEnabled: Bool
}

extension FrigateConfig: Decodable {
    private enum CodingKeys: String, CodingKey {
        case version, cameras, auth
    }

    private struct CameraDTO: Decodable {
        let enabled: Bool
        let name: String
        let objects: Objects?
        let audio: Audio?

        struct Objects: Decodable { let track: [String]? }
        struct Audio: Decodable { let enabled: Bool? }
    }

    private struct Auth: Decodable { let enabled: Bool? }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.version = try container.decode(String.self, forKey: .version)
        let dtos = try container.decode([String: CameraDTO].self, forKey: .cameras)
        self.cameras = dtos
            .sorted { $0.key < $1.key }
            .map { key, dto in
                Camera(
                    name: key.isEmpty ? dto.name : key,
                    enabled: dto.enabled,
                    trackedObjects: dto.objects?.track ?? [],
                    hasAudio: dto.audio?.enabled ?? false
                )
            }
        self.authEnabled = (try? container.decode(Auth.self, forKey: .auth).enabled) ?? false
    }
}
