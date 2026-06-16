import SwiftData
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

    /// Snapshot service for event/camera imagery (passed to the views).
    let thumbnails: ThumbnailService

    private let interceptor: ReloginInterceptor
    private let client: FrigateClient
    /// Writes fetched events to the SwiftData cache so the camera-detail timeline
    /// (`@Query [CachedEvent]`) stays populated now that the Timeline is the only
    /// event fetcher (the old Events tab used to fill it).
    private let syncService: EventSyncService

    init(interceptor: ReloginInterceptor, client: FrigateClient, thumbnails: ThumbnailService,
         modelContainer: ModelContainer) {
        self.interceptor = interceptor
        self.client = client
        self.thumbnails = thumbnails
        self.syncService = EventSyncService(modelContainer: modelContainer)
    }

    @ObservationIgnored private var isLoading = false
    /// Cached day recordings (Phase 6) — fetched on initial load + pull-refresh,
    /// reused across the 20s polls so the large day response isn't re-fetched.
    @ObservationIgnored private var dayRecordings: [RecordingSegment] = []
    @ObservationIgnored private var recordingsChecked = false

    /// Static URL builders (no network) for event imagery + clip playback.
    func snapshotURL(for event: TimelineEvent) -> URL { client.eventSnapshotURL(id: event.id) }
    func clipURL(for event: TimelineEvent) -> URL { client.eventClipURL(id: event.id) }
    /// Camera latest.jpg, for the live-glance strip tiles.
    func cameraSnapshotURL(for camera: CameraStatus) -> URL { client.snapshotURL(camera: camera.id) }

    /// Fetches a single event by id (notification deep-link). nil if it's gone
    /// or unreachable — mirrors the prior EventDetailLoader fetch.
    func event(byID id: String) async -> TimelineEvent? {
        guard let event = try? await interceptor.execute({ try await $0.event(id: id) }) else { return nil }
        return Self.timelineEvent(from: event)
    }

    /// `showLoading: false` is the silent foreground-poll path (no skeleton flash).
    func load(showLoading: Bool = true) async {
        // Coalesce overlapping loads (poll vs. pull-to-refresh vs. initial) so we
        // don't double-fetch or write results out of order.
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        if showLoading, entries.isEmpty { state = .loading }
        do {
            // Sequential (not async let): the interceptor is a non-Sendable
            // @MainActor object, so it can't be captured into concurrent child
            // tasks under strict concurrency. Two small calls — cost is trivial.
            let frigateEvents = try await interceptor.execute { try await $0.events(
                cameras: [], labels: [], before: nil, after: nil, limit: 50) }
            let frigateCameras = try await interceptor.execute { try await $0.cameras() }

            // Mirror the old Events feed: persist to SwiftData so the
            // camera-detail timeline's @Query has markers. Best-effort.
            try? await syncService.ingest(frigateEvents)
            try? await syncService.prune()

            let mapped = frigateEvents.map(Self.timelineEvent(from:))
            entries = mapped.map(TimelineEntry.event)

            // Phase 6: detect continuous recordings (re-checked on initial load +
            // pull-refresh, cached across polls). Present → flip out of degraded
            // mode and render a real footage scrubber.
            if showLoading || !recordingsChecked {
                dayRecordings = await fetchDayRecordings(cameras: frigateCameras)
                recordingsChecked = true
            }
            let hasRecordings = !dayRecordings.isEmpty
            capabilities = ServerCapabilities(hasRecordings: hasRecordings)
            cameras = Self.cameraStatuses(cameras: frigateCameras, events: mapped, recording: hasRecordings)
            if hasRecordings {
                let dayStart = Calendar.current.startOfDay(for: Date())
                let now = Date()
                scrubber = FootageScrubberBuilder.scrubber(
                    recordings: dayRecordings, events: mapped,
                    windowStart: dayStart, windowEnd: now, now: now)
            } else {
                scrubber = Self.degradedScrubber(from: mapped)
            }
            state = .loaded
        } catch {
            // A failed silent poll keeps the cached feed visible.
            if entries.isEmpty { state = .failed(friendlyMessage(for: error)) }
        }
    }

    /// Fetches today's recordings from a representative (enabled) camera. Empty
    /// if no recordings or the endpoint isn't supported (older Frigate) — either
    /// way the app stays in events-only degraded mode.
    private func fetchDayRecordings(cameras: [Camera]) async -> [RecordingSegment] {
        guard let probe = cameras.first(where: { $0.enabled }) else { return [] }
        let dayStart = Calendar.current.startOfDay(for: Date())
        let now = Date()
        return (try? await interceptor.execute {
            try await $0.recordings(camera: probe.name, after: dayStart, before: now)
        }) ?? []
    }

    /// Deletes an event server-side (source of truth) then drops it locally.
    /// Returns false only on a real failure; an already-gone event is success.
    func delete(_ event: TimelineEvent) async -> Bool {
        do {
            try await interceptor.execute { try await $0.deleteEvent(id: event.id) }
        } catch FrigateError.notFound {
            // Already gone on the server — treat as success.
        } catch {
            return false
        }
        // Drop from the cache too so the camera-detail timeline marker clears.
        try? await syncService.delete(id: event.id)
        entries.removeAll { entry in
            if case .event(let e) = entry { return e.id == event.id }
            return false
        }
        return true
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
            hasClip: event.hasClip,
            cameraID: event.camera
        )
    }

    static func cameraStatuses(cameras: [Camera], events: [TimelineEvent], recording: Bool = false) -> [CameraStatus] {
        cameras.map { camera in
            let latest = events.first { $0.camera == camera.displayName }
            let detectionText = latest.map { "\($0.label) · \($0.timeText)" } ?? "No recent events"
            return CameraStatus(
                id: camera.name,
                displayName: camera.displayName,
                isLive: camera.enabled,
                // Server-wide recordings flag (detected from a representative
                // camera); per-camera record config isn't surfaced yet.
                isRecording: recording && camera.enabled,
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
