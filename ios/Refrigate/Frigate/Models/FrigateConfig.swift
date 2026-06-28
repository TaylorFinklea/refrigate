import Foundation

/// A Frigate camera group (configured in Frigate's UI / config under
/// `camera_groups`) — a named subset of cameras the user can filter the grid by.
struct CameraGroup: Equatable, Sendable, Identifiable {
    var id: String { name }
    let name: String
    let cameras: [String]
    let order: Int
}

struct FrigateConfig: Equatable, Sendable {
    let version: String
    let cameras: [Camera]
    let groups: [CameraGroup]
    let authEnabled: Bool
}

extension FrigateConfig: Decodable {
    private enum CodingKeys: String, CodingKey {
        case version, cameras, auth
        case cameraGroups = "camera_groups"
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

    private struct CameraGroupDTO: Decodable {
        let cameras: [String]?
        let order: Int?
    }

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
        // `camera_groups` is optional + best-effort: a missing/odd shape yields no
        // groups (the grid just shows "All") rather than failing the whole config.
        let groupDTOs = (try? container.decode([String: CameraGroupDTO].self, forKey: .cameraGroups)) ?? [:]
        self.groups = groupDTOs
            .map { CameraGroup(name: $0.key, cameras: $0.value.cameras ?? [], order: $0.value.order ?? 0) }
            .sorted { ($0.order, $0.name) < ($1.order, $1.name) }
        self.authEnabled = (try? container.decode(Auth.self, forKey: .auth).enabled) ?? false
    }
}
