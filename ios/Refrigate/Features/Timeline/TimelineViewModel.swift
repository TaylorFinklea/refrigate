import SwiftUI

/// Drives the Unified Timeline from a live Frigate server. Mirrors the
/// `CamerasViewModel` pattern (`@MainActor @Observable`, interceptor-backed
/// `load()`). Maps `FrigateEvent`/`Camera` into the redesign's display models.
///
/// Capabilities default to `.degraded`: the continuous-recording (Phase 6)
/// backend isn't built, so the live app runs events-only until it ships. When
/// `/vod` lands, flip `capabilities` (and populate `scrubber.cells`) and the
/// full filmstrip drops in with no screen changes.
@MainActor
@Observable
final class TimelineViewModel {
    enum State: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    var state: State = .idle
    var entries: [TimelineEntry] = []
    var cameras: [CameraStatus] = []
    var capabilities: ServerCapabilities = .degraded
    var scrubber: TimeScrubberModel = MockTimelineData.degradedScrubber

    private let interceptor: ReloginInterceptor

    init(interceptor: ReloginInterceptor) {
        self.interceptor = interceptor
    }

    func load() async {
        state = .loading
        do {
            // Sequential (not async let): the interceptor is a non-Sendable
            // @MainActor object, so it can't be captured into concurrent child
            // tasks under strict concurrency. Two small calls — cost is trivial.
            let frigateEvents = try await interceptor.execute { try await $0.events(
                cameras: [], labels: [], before: nil, after: nil, limit: 50) }
            let frigateCameras = try await interceptor.execute { try await $0.cameras() }

            let mapped = frigateEvents.map(Self.timelineEvent(from:))
            entries = mapped.map(TimelineEntry.event)
            cameras = Self.cameraStatuses(cameras: frigateCameras, events: mapped)
            scrubber = Self.degradedScrubber(from: mapped)
            state = .loaded
        } catch {
            state = .failed(friendlyMessage(for: error))
        }
    }

    // MARK: - Mapping

    static func timelineEvent(from event: FrigateEvent) -> TimelineEvent {
        let detectionClass = DetectionClass(label: event.label)
        // Frigate puts a recognized face / plate in `sub_label`. Surface the
        // name as the display label for people; keep the object class otherwise.
        let recognizedFace = detectionClass == .person ? event.subLabel : nil
        let plate = detectionClass == .vehicle ? event.subLabel : nil
        let displayLabel = recognizedFace?.capitalized ?? event.label.capitalized
        let end = event.endTime ?? Date()
        return TimelineEvent(
            id: event.id,
            detectionClass: detectionClass,
            label: displayLabel,
            score: event.score,
            camera: Camera(name: event.camera, enabled: true, trackedObjects: [], hasAudio: false).displayName,
            zone: event.zones.first(where: { !$0.isEmpty }).map(Self.prettify) ?? "—",
            start: event.startTime,
            duration: max(0, end.timeIntervalSince(event.startTime)),
            plate: plate,
            recognizedFace: recognizedFace,
            hasClip: event.hasClip
        )
    }

    static func cameraStatuses(cameras: [Camera], events: [TimelineEvent]) -> [CameraStatus] {
        cameras.map { camera in
            let latest = events.first { $0.camera == camera.displayName }
            let detectionText = latest.map { "\($0.label) · \($0.timeText)" } ?? "No recent events"
            return CameraStatus(
                id: camera.name,
                displayName: camera.displayName,
                isLive: camera.enabled,
                // Recording state is a Phase-6 capability — unknown until /vod ships.
                isRecording: false,
                isOnline: camera.enabled,
                lastSeen: latest?.start,
                detectionText: detectionText,
                detectionClass: latest?.detectionClass
            )
        }
    }

    /// Events-only scrubber: place ticks across the day's span, no footage cells.
    static func degradedScrubber(from events: [TimelineEvent]) -> TimeScrubberModel {
        guard let newest = events.map(\.start).max(),
              let oldest = events.map(\.start).min(),
              newest > oldest else {
            return MockTimelineData.degradedScrubber
        }
        let span = newest.timeIntervalSince(oldest)
        let ticks = events.prefix(12).enumerated().map { index, event in
            TimeScrubberModel.Tick(
                id: index,
                fraction: 1 - (newest.timeIntervalSince(event.start) / span),
                detectionClass: event.detectionClass
            )
        }
        return TimeScrubberModel(
            cells: [], ticks: Array(ticks), playheadFraction: 0,
            playheadIsLive: false, hourLabels: [], nowLabel: nil)
    }

    private static func prettify(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ")
           .replacingOccurrences(of: "-", with: " ")
           .split(separator: " ")
           .map { $0.prefix(1).uppercased() + $0.dropFirst() }
           .joined(separator: " ")
    }
}
