import Foundation
import SwiftData

@Model
final class CachedEvent {
    #Unique<CachedEvent>([\.id])

    var id: String
    var camera: String
    var label: String
    var subLabel: String?
    var startTime: Date
    var endTime: Date?
    var score: Double
    var hasClip: Bool
    var hasSnapshot: Bool
    var zones: [String]
    var cachedAt: Date

    init(
        id: String,
        camera: String,
        label: String,
        subLabel: String?,
        startTime: Date,
        endTime: Date?,
        score: Double,
        hasClip: Bool,
        hasSnapshot: Bool,
        zones: [String],
        cachedAt: Date
    ) {
        self.id = id
        self.camera = camera
        self.label = label
        self.subLabel = subLabel
        self.startTime = startTime
        self.endTime = endTime
        self.score = score
        self.hasClip = hasClip
        self.hasSnapshot = hasSnapshot
        self.zones = zones
        self.cachedAt = cachedAt
    }

    convenience init(from event: FrigateEvent, cachedAt: Date = .now) {
        self.init(
            id: event.id,
            camera: event.camera,
            label: event.label,
            subLabel: event.subLabel,
            startTime: event.startTime,
            endTime: event.endTime,
            score: event.score,
            hasClip: event.hasClip,
            hasSnapshot: event.hasSnapshot,
            zones: event.zones,
            cachedAt: cachedAt
        )
    }

    /// UI-friendly object label, e.g. "person" -> "Person".
    var displayLabel: String {
        guard let first = label.first else { return label }
        return first.uppercased() + label.dropFirst()
    }

    /// Event duration in seconds, or nil while the event is still in progress.
    var duration: TimeInterval? {
        endTime.map { $0.timeIntervalSince(startTime) }
    }
}
