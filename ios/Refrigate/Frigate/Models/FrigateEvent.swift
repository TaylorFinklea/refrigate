import Foundation

/// A single Frigate-detected event, decoded from `/api/events`. Plain value
/// type — never persisted directly; mapped into `CachedEvent` for storage.
struct FrigateEvent: Equatable, Identifiable, Sendable {
    let id: String
    let camera: String
    let label: String
    let subLabel: String?
    let startTime: Date
    let endTime: Date?
    let score: Double
    let hasClip: Bool
    let hasSnapshot: Bool
    let zones: [String]
}

extension FrigateEvent: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, camera, label
        case subLabel = "sub_label"
        case startTime = "start_time"
        case endTime = "end_time"
        case topScore = "top_score"
        case score
        case hasClip = "has_clip"
        case hasSnapshot = "has_snapshot"
        case zones
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.camera = try c.decode(String.self, forKey: .camera)
        self.label = try c.decode(String.self, forKey: .label)
        self.subLabel = try c.decodeIfPresent(String.self, forKey: .subLabel)

        let start = try c.decode(Double.self, forKey: .startTime)
        self.startTime = Date(timeIntervalSince1970: start)
        if let end = try c.decodeIfPresent(Double.self, forKey: .endTime) {
            self.endTime = Date(timeIntervalSince1970: end)
        } else {
            self.endTime = nil
        }

        // Frigate exposes the detection confidence as `top_score` on newer
        // builds and `score` on older ones. Prefer top_score, fall back to
        // score, default 0.
        let topScore = try c.decodeIfPresent(Double.self, forKey: .topScore)
        let score = try c.decodeIfPresent(Double.self, forKey: .score)
        self.score = topScore ?? score ?? 0

        self.hasClip = (try c.decodeIfPresent(Bool.self, forKey: .hasClip)) ?? false
        self.hasSnapshot = (try c.decodeIfPresent(Bool.self, forKey: .hasSnapshot)) ?? false
        self.zones = (try c.decodeIfPresent([String].self, forKey: .zones)) ?? []
    }
}
