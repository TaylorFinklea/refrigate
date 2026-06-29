import Foundation

/// A Frigate **review item** (`/api/review`, Frigate 0.14+) — a reviewed segment
/// of activity classified as an `alert` or a lower-priority `detection`, with the
/// objects/zones involved and the underlying detection event IDs. This is modern
/// Frigate's "what happened" unit (richer than a raw `/api/events` row).
struct ReviewItem: Identifiable, Equatable, Sendable {
    enum Severity: String, Sendable, Equatable {
        case alert
        case detection
    }

    let id: String
    let camera: String
    let severity: Severity
    let start: Date
    /// nil while the segment is still in progress (no end yet).
    let end: Date?
    let objects: [String]
    let zones: [String]
    let audio: [String]
    /// IDs of the underlying detection events (for thumbnails / drill-in).
    let detectionIDs: [String]
    let hasBeenReviewed: Bool

    /// Copy with a flipped reviewed flag — for optimistic UI before the reload.
    func withReviewed(_ reviewed: Bool) -> ReviewItem {
        ReviewItem(id: id, camera: camera, severity: severity, start: start, end: end,
                   objects: objects, zones: zones, audio: audio,
                   detectionIDs: detectionIDs, hasBeenReviewed: reviewed)
    }
}

extension ReviewItem: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, camera, severity, data
        case startTime = "start_time"
        case endTime = "end_time"
        case hasBeenReviewed = "has_been_reviewed"
    }

    private struct DataDTO: Decodable {
        let objects: [String]?
        let zones: [String]?
        let audio: [String]?
        let detections: [String]?
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        camera = try c.decode(String.self, forKey: .camera)
        // Unknown/missing severity → treat as the lower-priority detection.
        severity = Severity(rawValue: (try? c.decode(String.self, forKey: .severity)) ?? "") ?? .detection
        start = Date(timeIntervalSince1970: try c.decode(Double.self, forKey: .startTime))
        end = (try? c.decode(Double.self, forKey: .endTime)).map { Date(timeIntervalSince1970: $0) }
        hasBeenReviewed = (try? c.decode(Bool.self, forKey: .hasBeenReviewed)) ?? false
        let data = try? c.decode(DataDTO.self, forKey: .data)
        objects = data?.objects ?? []
        zones = data?.zones ?? []
        audio = data?.audio ?? []
        detectionIDs = data?.detections ?? []
    }
}
