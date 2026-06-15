import Foundation

/// Filter applied to the Unified Timeline: an optional detection-class lane and
/// an optional camera set. Empty/nil means "everything".
struct TimelineFilter: Equatable, Sendable {
    /// nil → all classes.
    var detectionClass: DetectionClass?
    /// Empty → all cameras. Keyed by `TimelineEvent.camera` (display name).
    var cameras: Set<String> = []

    var isActive: Bool { detectionClass != nil || !cameras.isEmpty }

    /// Number of active facets, for the header badge.
    var activeCount: Int { (detectionClass != nil ? 1 : 0) + (cameras.isEmpty ? 0 : 1) }

    func matches(_ event: TimelineEvent) -> Bool {
        if let detectionClass, event.detectionClass != detectionClass { return false }
        if !cameras.isEmpty, !cameras.contains(event.camera) { return false }
        return true
    }

    /// Filters a timeline stream. No-footage gaps are dropped while any facet is
    /// active (a gap isn't class/camera-specific).
    func apply(to entries: [TimelineEntry]) -> [TimelineEntry] {
        guard isActive else { return entries }
        return entries.compactMap { entry in
            switch entry {
            case .event(let event): matches(event) ? entry : nil
            case .gap: nil
            }
        }
    }
}
