import Foundation

enum TimeRange: String, CaseIterable, Sendable, Identifiable {
    case lastHour
    case today
    case last24h
    case last7d
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lastHour: return "Last Hour"
        case .today: return "Today"
        case .last24h: return "Last 24 Hours"
        case .last7d: return "Last 7 Days"
        case .all: return "All Time"
        }
    }

    /// The earliest event time included by this range, measured from `reference`.
    func cutoff(from reference: Date = .now) -> Date {
        switch self {
        case .lastHour: return reference.addingTimeInterval(-3_600)
        case .today: return Calendar.current.startOfDay(for: reference)
        case .last24h: return reference.addingTimeInterval(-86_400)
        case .last7d: return reference.addingTimeInterval(-7 * 86_400)
        case .all: return .distantPast
        }
    }
}

struct EventFilter: Equatable, Hashable, Sendable {
    var cameras: Set<String> = []
    var labels: Set<String> = []
    var range: TimeRange = .all

    /// Number of distinct active filter dimensions, for the toolbar badge.
    var activeCount: Int {
        var count = 0
        if !cameras.isEmpty { count += 1 }
        if !labels.isEmpty { count += 1 }
        if range != .all { count += 1 }
        return count
    }

    /// The object labels offered in the filter UI. Sourced from the union of
    /// every camera's tracked objects — the authoritative list of what Frigate
    /// can detect on this server — plus any `extra` labels (e.g. ones already
    /// selected), de-duplicated and sorted so the list is stable. Replaces a
    /// hardcoded six-label list that silently hid package/license_plate/custom
    /// detections the server actually tracks.
    static func availableLabels(cameras: [Camera], including extra: [String] = []) -> [String] {
        var labels = Set<String>()
        for camera in cameras { labels.formUnion(camera.trackedObjects) }
        labels.formUnion(extra)
        return labels.sorted()
    }
}
