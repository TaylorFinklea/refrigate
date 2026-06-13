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
        case data
        case hasClip = "has_clip"
        case hasSnapshot = "has_snapshot"
        case zones
    }

    /// Modern Frigate (0.13+) nests detection confidence in a `data` object; the
    /// top-level `top_score`/`score` columns are deprecated (still returned, but
    /// may be stale/absent on newer events). `top_score` is the best confidence
    /// across the event; `score` is the snapshot frame's confidence.
    private struct DetectionData: Decodable {
        let topScore: Double?
        let score: Double?
        private enum CodingKeys: String, CodingKey {
            case topScore = "top_score"
            case score
        }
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

        // Prefer the authoritative nested `data` confidence (modern Frigate),
        // falling back to the deprecated top-level columns for older builds.
        // Within each source prefer `top_score` (event-best) over `score`
        // (snapshot frame). Default 0 when none are present. `try?` so an
        // unexpectedly-shaped `data` degrades to the top-level fallback instead
        // of aborting the whole `[FrigateEvent]` decode.
        let data = try? c.decodeIfPresent(DetectionData.self, forKey: .data)
        let topScore = try c.decodeIfPresent(Double.self, forKey: .topScore)
        let score = try c.decodeIfPresent(Double.self, forKey: .score)
        self.score = data?.topScore ?? data?.score ?? topScore ?? score ?? 0

        self.hasClip = (try c.decodeIfPresent(Bool.self, forKey: .hasClip)) ?? false
        self.hasSnapshot = (try c.decodeIfPresent(Bool.self, forKey: .hasSnapshot)) ?? false
        self.zones = (try c.decodeIfPresent([String].self, forKey: .zones)) ?? []
    }
}
