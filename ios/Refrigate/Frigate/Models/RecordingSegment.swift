import Foundation

/// One continuous-recording segment from Frigate's `/api/<camera>/recordings`
/// (Frigate 0.14+). Gaps between consecutive segments = no footage. The `id`
/// field's JSON type varies across versions, so it's synthesized from the
/// timestamps rather than decoded (robust + stable).
struct RecordingSegment: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let startTime: Date
    let endTime: Date
    let duration: TimeInterval

    private enum CodingKeys: String, CodingKey {
        case startTime = "start_time"
        case endTime = "end_time"
        case duration
    }

    init(startTime: Date, endTime: Date, duration: TimeInterval? = nil) {
        self.startTime = startTime
        self.endTime = endTime
        self.duration = duration ?? endTime.timeIntervalSince(startTime)
        self.id = "\(startTime.timeIntervalSince1970)-\(endTime.timeIntervalSince1970)"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let start = try container.decode(TimeInterval.self, forKey: .startTime)
        let end = try container.decode(TimeInterval.self, forKey: .endTime)
        self.startTime = Date(timeIntervalSince1970: start)
        self.endTime = Date(timeIntervalSince1970: end)
        self.duration = (try? container.decode(TimeInterval.self, forKey: .duration)) ?? (end - start)
        self.id = "\(start)-\(end)"
    }
}
