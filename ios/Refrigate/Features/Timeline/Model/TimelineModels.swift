import SwiftUI

// Display models for the Unified Timeline redesign. These are view-facing value
// types — Sendable, preview-friendly, and decoupled from `FrigateEvent` /
// `Camera` so the screens render from mock data without a live server. A live
// adapter maps the Frigate types into these (see TimelineDataSource).

// MARK: - Detection class

/// Semantic grouping of a Frigate label into the redesign's three color lanes.
enum DetectionClass: String, Sendable, Hashable, CaseIterable, Codable {
    case person, vehicle, animal, other

    /// Classifies a raw Frigate label string. Frigate emits COCO labels
    /// (person, car, truck, dog, cat, …); recognized faces still carry the
    /// `person` label, so face events stay in the person lane.
    init(label: String) {
        switch label.lowercased() {
        case "person", "face":
            self = .person
        case "car", "truck", "bus", "motorcycle", "bicycle", "vehicle", "boat", "train":
            self = .vehicle
        case "dog", "cat", "bird", "horse", "animal", "rabbit", "squirrel", "deer", "bear":
            self = .animal
        default:
            self = .other
        }
    }

    var color: Color {
        switch self {
        case .person: .signalPerson
        case .vehicle: .signalVehicle
        case .animal: .signalAnimal
        case .other: .signalMuted
        }
    }
}

// MARK: - Timeline event

/// A single detection rendered on the timeline / in the event list.
struct TimelineEvent: Identifiable, Sendable, Hashable {
    let id: String
    let detectionClass: DetectionClass
    /// Display label — the object class ("Person", "Car") or a recognized name.
    let label: String
    /// Confidence 0...1 (matches `FrigateEvent.score`).
    let score: Double
    /// Display camera name (prettified).
    let camera: String
    let zone: String
    let start: Date
    let duration: TimeInterval
    let plate: String?
    let recognizedFace: String?
    let hasClip: Bool
    /// Raw Frigate camera name (for recordings/`/vod` URLs). Defaults empty so
    /// mock/test constructors are unaffected; the live mapping sets it.
    var cameraID: String = ""

    var color: Color { detectionClass.color }
    var scorePercent: Int { Int((score * 100).rounded()) }
    var scoreText: String { "\(scorePercent)%" }
    var timeText: String { start.formatted(.dateTime.hour().minute()) }
    var durationText: String { Self.durationText(duration) }

    /// EventRow line 1, e.g. "Person 87% · Front Door".
    var oneLine: String { "\(label) \(scoreText) · \(camera)" }
    /// EventRow line 2, e.g. "Porch · 1:52 PM · 0:14".
    var subLine: String { "\(zone) · \(timeText) · \(durationText)" }

    static func durationText(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded())
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Footage gap

/// A span with no continuous recording, rendered as a GapRow / hatch segment.
struct FootageGap: Identifiable, Sendable, Hashable {
    let id: String
    /// Newer boundary of the gap (gaps render newest-first in the list).
    let newer: Date
    /// Older boundary of the gap.
    let older: Date

    /// "1:05 PM – 12:40 PM"
    var rangeText: String {
        let style = Date.FormatStyle.dateTime.hour().minute()
        return "\(newer.formatted(style)) – \(older.formatted(style))"
    }
}

/// One row in the timeline list: either an event or a no-footage gap.
enum TimelineEntry: Identifiable, Sendable, Hashable {
    case event(TimelineEvent)
    case gap(FootageGap)

    var id: String {
        switch self {
        case .event(let e): "event-\(e.id)"
        case .gap(let g): "gap-\(g.id)"
        }
    }
}

// MARK: - Camera status

/// A camera's live/recording/online status for the gallery + sidebar.
struct CameraStatus: Identifiable, Sendable, Hashable, Codable {
    let id: String
    let displayName: String
    let isLive: Bool
    let isRecording: Bool
    let isOnline: Bool
    let lastSeen: Date?
    /// The latest-detection caption, e.g. "Person · 1:52" or "No recent events".
    let detectionText: String
    /// Color lane for the detection dot; nil → muted (offline / no detection).
    let detectionClass: DetectionClass?

    var detectionColor: Color { detectionClass?.color ?? .signalMuted }
}

// MARK: - Server capabilities

/// Capability flags negotiated from the server. `hasRecordings` gates the whole
/// footage/scrub layer (Phase 6) — false → events-only degraded mode.
struct ServerCapabilities: Sendable, Hashable {
    var hasRecordings: Bool

    /// The current default: the continuous-recording backend isn't built yet,
    /// so the app ships in degraded (events-only) mode until Phase 6.
    static let degraded = ServerCapabilities(hasRecordings: false)
    static let full = ServerCapabilities(hasRecordings: true)
}

// MARK: - Time scrubber model

/// The signature filmstrip scrubber's render model. Maps 1:1 to the HTML: a row
/// of weighted cells (recorded footage or a hatched gap), label-color event
/// ticks at fractional positions, and a draggable playhead.
struct TimeScrubberModel: Sendable, Hashable {
    struct Cell: Identifiable, Sendable, Hashable {
        let id: Int
        /// Flex weight (relative width within the strip).
        let weight: Double
        /// True → 45° amber hatch "no footage" segment instead of footage.
        let isGap: Bool
    }

    struct Tick: Identifiable, Sendable, Hashable {
        let id: Int
        /// 0...1 horizontal position across the strip.
        let fraction: Double
        let detectionClass: DetectionClass

        var color: Color { detectionClass.color }
    }

    var cells: [Cell]
    var ticks: [Tick]
    /// 0...1 playhead position.
    var playheadFraction: Double
    /// Playhead ring color — live green when at NOW, recording amber when scrubbing past.
    var playheadIsLive: Bool
    /// Hour ruler labels (left→right), e.g. ["12 PM", "1 PM"].
    var hourLabels: [String]
    /// Trailing NOW label, e.g. "NOW" or "NOW · 2 PM"; nil hides it.
    var nowLabel: String?

    var playheadColor: Color { playheadIsLive ? .signalLive : .signalRecording }
}
