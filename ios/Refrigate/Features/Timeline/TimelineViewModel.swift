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
    /// The degraded (events-only) scrubber model. The recordings path renders a
    /// zoomable window from `footageSpans`/`footageEvents` instead.
    var scrubber: TimeScrubberModel = MockTimelineData.degradedScrubber
    /// Pre-merged footage spans + the day's events + the day window — fed to the
    /// zoomable bottom scrubber, which renders any sub-window from them cheaply.
    var footageSpans: [FootageSegment] = []
    var footageEvents: [TimelineEvent] = []
    var footageWindow: ClosedRange<Date>?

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
    /// Cached day recordings (Phase 6). Probed on initial load + pull-refresh,
    /// and retried each poll until a definitive (non-error) result, then reused
    /// across the 20s polls so the large day response isn't re-fetched.
    @ObservationIgnored private var dayRecordings: [RecordingSegment] = []
    @ObservationIgnored private var recordingsChecked = false
    /// When the cached `dayRecordings` were probed. Drives re-probing: the strip
    /// would otherwise freeze at the first probe for the whole session (and go
    /// blank after midnight). It's also the footage window's end so the probe's
    /// `before:` cutoff and the window edge are the same instant (no trailing gap).
    @ObservationIgnored private var lastProbeAt: Date?
    /// Re-probe recordings at most this often on the silent poll (the day response
    /// can be large); user refresh + day-rollover force a probe regardless.
    private static let recordingsRefreshInterval: TimeInterval = 120
    /// The camera whose footage backs the cross-camera bottom scrubber, plus the
    /// time window it spans — used to map a tapped scrubber fraction back to a
    /// real camera + timestamp for the recorded player.
    @ObservationIgnored private var scrubberCameraID: String?
    @ObservationIgnored private var scrubberWindow: (start: Date, end: Date)?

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
    /// `forceProbe: true` re-probes recordings regardless of the throttle (user
    /// pull-to-refresh) so a server that just started recording isn't stuck.
    func load(showLoading: Bool = true, forceProbe: Bool = false) async {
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

            // Phase 6: detect continuous recordings. Re-probe on initial load, on
            // user refresh, until the first definitive result, when the day rolls
            // over (else yesterday's segments blank out today's window), or once
            // the throttle elapses (else the strip freezes for the whole session).
            let now = Date()
            let dayStart = Calendar.current.startOfDay(for: now)
            let dayRolled = lastProbeAt.map { !Calendar.current.isDate($0, inSameDayAs: now) } ?? true
            let throttleElapsed = lastProbeAt.map { now.timeIntervalSince($0) > Self.recordingsRefreshInterval } ?? true
            if showLoading || forceProbe || !recordingsChecked || dayRolled || throttleElapsed {
                if let recordings = await fetchDayRecordings(cameras: frigateCameras, dayStart: dayStart, before: now) {
                    dayRecordings = recordings
                    recordingsChecked = true
                    lastProbeAt = now
                }
                // nil = the probe failed (transient network blip). Leave
                // recordingsChecked false so the next poll retries instead of
                // latching a recording-capable server into events-only mode.
            }
            // The window ends at the probe instant the cached segments cover — so
            // the playhead sits at the latest known footage and there's no phantom
            // gap between the probe cutoff and "now". Cross-midnight stale cache
            // (windowEnd ≤ dayStart) falls back to the degraded scrubber.
            let windowEnd = lastProbeAt ?? now
            let hasRecordings = !dayRecordings.isEmpty && windowEnd > dayStart
            capabilities = ServerCapabilities(hasRecordings: hasRecordings)
            cameras = Self.cameraStatuses(cameras: frigateCameras, events: mapped, recording: hasRecordings)
            if hasRecordings {
                scrubberWindow = (dayStart, windowEnd)
                // Merge once; the zoomable scrubber renders any sub-window from these.
                footageSpans = FootageScrubberBuilder.mergeSpans(dayRecordings)
                footageEvents = mapped
                footageWindow = dayStart...windowEnd
            } else {
                scrubberWindow = nil
                footageSpans = []
                footageEvents = []
                footageWindow = nil
                scrubber = Self.degradedScrubber(from: mapped)
            }
            state = .loaded
        } catch {
            // A failed silent poll keeps the cached feed visible.
            if entries.isEmpty { state = .failed(friendlyMessage(for: error)) }
        }
    }

    /// Probes up to 3 enabled cameras for today's recordings. Returns the first
    /// non-empty result; `[]` if all probes definitively returned empty (no
    /// recordings / unsupported); `nil` if every probe errored (transient —
    /// caller should retry rather than conclude degraded). Probing several
    /// cameras avoids one non-recording camera suppressing the whole flip.
    private func fetchDayRecordings(cameras: [Camera], dayStart: Date, before: Date) async -> [RecordingSegment]? {
        let probes = cameras.filter(\.enabled).prefix(3)
        guard !probes.isEmpty else { return [] }
        var sawError = false
        for camera in probes {
            do {
                let recordings = try await interceptor.execute {
                    try await $0.recordings(camera: camera.name, after: dayStart, before: before)
                }
                if !recordings.isEmpty {
                    // Remember which camera's footage backs the bottom scrubber so
                    // a tapped fraction can open that camera's recorded player.
                    scrubberCameraID = camera.name
                    return recordings
                }
            } catch {
                sawError = true
            }
        }
        return sawError ? nil : []
    }

    /// Maps a tapped wall-clock time on the scrubber to the camera + timestamp to
    /// open the recorded player at (clamped to the day window). nil when there's
    /// no footage scrubber.
    func scrubDestination(at date: Date) -> (cameraID: String, displayName: String, time: Date)? {
        guard capabilities.hasRecordings,
              let cameraID = scrubberCameraID,
              let window = scrubberWindow,
              window.end > window.start else { return nil }
        let clamped = min(max(date, window.start), window.end)
        let displayName = Camera(name: cameraID, enabled: true, trackedObjects: [], hasAudio: false).displayName
        return (cameraID, displayName, clamped)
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
        // Also drop the scrubber tick so a deleted event doesn't linger on the
        // footage scrubber after the list row is gone.
        footageEvents.removeAll { $0.id == event.id }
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
        let starts = events.map(\.start)
        guard let newest = starts.max(), let oldest = starts.min() else {
            return MockTimelineData.degradedScrubber
        }
        // A single event — or several sharing a timestamp — has zero span; clamp
        // so the fraction math can't collapse and silently drop every tick.
        let span = max(1, newest.timeIntervalSince(oldest))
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
