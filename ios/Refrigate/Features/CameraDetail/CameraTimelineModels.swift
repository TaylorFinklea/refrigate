import Foundation

enum CameraDetailMode: String, CaseIterable, Identifiable {
    case timeline
    case live

    // Bumped to V2 so the new Live-first default takes effect for existing users
    // (tapping a camera lands on the big live view, not the recorded timeline);
    // the choice still persists per the new key after the first switch.
    static let storageKey = "cameraDetailModeV2"
    static let defaultMode: CameraDetailMode = .live

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timeline: "Timeline"
        case .live: "Live"
        }
    }

    var systemImage: String {
        switch self {
        case .timeline: "film.stack"
        case .live: "dot.radiowaves.left.and.right"
        }
    }

    static func persisted(rawValue: String?) -> CameraDetailMode {
        guard let rawValue, let mode = CameraDetailMode(rawValue: rawValue) else {
            return defaultMode
        }
        return mode
    }
}

enum TimelinePreviewFormat: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case mp4
    case gif

    var id: String { rawValue }
    var pathExtension: String { rawValue }
    var acceptHeader: String {
        switch self {
        case .mp4: "video/mp4"
        case .gif: "image/gif"
        }
    }
}

struct TimelinePreviewFormatProbe: Equatable {
    enum Result: Equatable {
        case available(TimelinePreviewFormat)
        case unavailable
    }

    var preferred: TimelinePreviewFormat?

    var attempts: [TimelinePreviewFormat] {
        if let preferred {
            [preferred] + TimelinePreviewFormat.allCases.filter { $0 != preferred }
        } else {
            TimelinePreviewFormat.allCases
        }
    }

    func resolve(_ succeeds: (TimelinePreviewFormat) -> Bool) -> Result {
        for format in attempts where succeeds(format) {
            return .available(format)
        }
        return .unavailable
    }
}

struct TimelineDayScope: Equatable {
    let start: Date
    let end: Date

    init(containing date: Date, calendar: Calendar) {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(24 * 60 * 60)
        self.start = start
        self.end = end
    }

    private init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    func advanced(by days: Int, calendar: Calendar) -> TimelineDayScope {
        let newStart = calendar.date(byAdding: .day, value: days, to: start) ?? start.addingTimeInterval(Double(days) * 24 * 60 * 60)
        let newEnd = calendar.date(byAdding: .day, value: 1, to: newStart) ?? newStart.addingTimeInterval(24 * 60 * 60)
        return TimelineDayScope(start: newStart, end: newEnd)
    }

    func initialPlayhead(near date: Date) -> Date {
        clamp(date)
    }

    func date(at fraction: Double) -> Date {
        let bounded = min(max(fraction, 0), 1)
        return start.addingTimeInterval(duration * bounded)
    }

    func fraction(for date: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(max(date.timeIntervalSince(start) / duration, 0), 1)
    }

    func clamp(_ date: Date) -> Date {
        if date < start { return start }
        if date >= end { return end.addingTimeInterval(-1) }
        return date
    }

    var duration: TimeInterval {
        end.timeIntervalSince(start)
    }
}

struct TimelinePreviewRange: Equatable, Sendable {
    let start: Date
    let end: Date
    let isCapped: Bool
}

struct TimelinePreviewRangePlanner: Equatable, Sendable {
    var maxDuration: TimeInterval = 60

    func range(from oldPlayhead: Date, to newPlayhead: Date) -> TimelinePreviewRange {
        let delta = newPlayhead.timeIntervalSince(oldPlayhead)
        guard abs(delta) > maxDuration else {
            return TimelinePreviewRange(
                start: min(oldPlayhead, newPlayhead),
                end: max(oldPlayhead, newPlayhead),
                isCapped: false
            )
        }

        if delta > 0 {
            return TimelinePreviewRange(
                start: newPlayhead.addingTimeInterval(-maxDuration),
                end: newPlayhead,
                isCapped: true
            )
        } else {
            return TimelinePreviewRange(
                start: newPlayhead,
                end: newPlayhead.addingTimeInterval(maxDuration),
                isCapped: true
            )
        }
    }
}

struct TimelinePreviewClip: Decodable, Equatable, Identifiable, Sendable {
    let camera: String
    let sourcePath: String
    let mediaType: String
    let startTime: Date
    let endTime: Date

    var id: String {
        "\(camera)-\(sourcePath)-\(startTime.timeIntervalSince1970)-\(endTime.timeIntervalSince1970)"
    }

    init(camera: String, sourcePath: String, mediaType: String, startTime: Date, endTime: Date) {
        self.camera = camera
        self.sourcePath = sourcePath
        self.mediaType = mediaType
        self.startTime = startTime
        self.endTime = endTime
    }

    private enum CodingKeys: String, CodingKey {
        case camera
        case sourcePath = "src"
        case mediaType = "type"
        case start
        case end
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        camera = try container.decode(String.self, forKey: .camera)
        sourcePath = try container.decode(String.self, forKey: .sourcePath)
        mediaType = try container.decode(String.self, forKey: .mediaType)
        startTime = Date(timeIntervalSince1970: try container.decode(TimeInterval.self, forKey: .start))
        endTime = Date(timeIntervalSince1970: try container.decode(TimeInterval.self, forKey: .end))
    }
}

struct TimelineEventSource: Equatable, Sendable {
    let id: String
    let camera: String
    let label: String
    let subLabel: String?
    let startTime: Date
    let endTime: Date?

    init(id: String, camera: String, label: String, subLabel: String?, startTime: Date, endTime: Date?) {
        self.id = id
        self.camera = camera
        self.label = label
        self.subLabel = subLabel
        self.startTime = startTime
        self.endTime = endTime
    }

    init(event: CachedEvent) {
        self.init(
            id: event.id,
            camera: event.camera,
            label: event.label,
            subLabel: event.subLabel,
            startTime: event.startTime,
            endTime: event.endTime
        )
    }
}

struct TimelineEventMarker: Equatable, Identifiable, Sendable {
    let id: String
    let title: String
    let subtitle: String?
    let startTime: Date
    let endTime: Date?

    var effectiveEndTime: Date {
        max(endTime ?? startTime.addingTimeInterval(10), startTime.addingTimeInterval(1))
    }
}

enum TimelineEventMarkerBuilder {
    static func markers(
        for camera: String,
        in scope: TimelineDayScope,
        events: [TimelineEventSource]
    ) -> [TimelineEventMarker] {
        events
            .filter { event in
                guard event.camera == camera else { return false }
                let eventEnd = event.endTime ?? event.startTime.addingTimeInterval(10)
                return event.startTime < scope.end && eventEnd > scope.start
            }
            .sorted { $0.startTime < $1.startTime }
            .map { event in
                TimelineEventMarker(
                    id: event.id,
                    title: event.label.capitalizedFirst,
                    subtitle: event.subLabel,
                    startTime: event.startTime,
                    endTime: event.endTime
                )
            }
    }
}

extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
