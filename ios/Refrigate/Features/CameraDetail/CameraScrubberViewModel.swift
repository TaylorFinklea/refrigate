import Foundation
import Observation

/// Owns the recorded-footage side of the camera-detail surface: fetches the
/// day's continuous recordings for ONE camera, merges them into footage spans
/// for the bottom scrubber, and lazily builds the HLS `RecordedPlayer` when the
/// user scrubs into the past. The live stream stays with `CameraDetailViewModel`;
/// this view model only knows about recordings.
@MainActor
@Observable
final class CameraScrubberViewModel {
    enum Phase: Equatable {
        case loading
        case ready
        case empty
        case failed(String)
    }

    let camera: Camera
    private let client: FrigateClient
    private let interceptor: ReloginInterceptor

    private(set) var phase: Phase = .loading
    /// Pre-merged footage spans + the day window feeding the bottom scrubber.
    private(set) var footageSpans: [FootageSegment] = []
    /// The day's events for THIS camera, mapped to display models — these feed the
    /// orange ticks on the bottom scrubber (parity with the main Timeline strip).
    private(set) var footageEvents: [TimelineEvent] = []
    private(set) var footageWindow: ClosedRange<Date>?
    /// Built lazily on the first seek; `nil` while the surface shows live.
    private(set) var player: RecordedPlayer?
    /// The wall-clock range the current player's VOD covers — a bounded window
    /// around the scrubbed time, NOT the whole footage extent (Frigate /vod 503s on
    /// huge ranges). Rebuilt when the user scrubs outside it.
    @ObservationIgnored private var vodRange: (start: Date, end: Date)?

    /// Low-res motion preview shown WHILE dragging the scrubber (Frigate
    /// preview.mp4). nil when not previewing.
    private(set) var previewPlayer: PreviewPlayer?
    @ObservationIgnored private var previewRange: (start: Date, end: Date)?
    /// The scrubber zoom span the current preview was built for — so changing zoom
    /// rebuilds the preview at the matching resolution.
    @ObservationIgnored private var previewBuiltSpan: TimeInterval = 0

    private let dayStart: Date
    private var loadTask: Task<Void, Never>?

    init(camera: Camera, client: FrigateClient, interceptor: ReloginInterceptor,
         now: Date = .now, calendar: Calendar = .current) {
        self.camera = camera
        self.client = client
        self.interceptor = interceptor
        self.dayStart = calendar.startOfDay(for: now)
    }

    /// Fetch the day's recordings and prepare the scrubber. The window is fixed
    /// at load time (`dayStart…now`), matching the standalone recorded scrubber;
    /// the LIVE pill returns to the live edge regardless.
    func load() {
        loadTask?.cancel()
        phase = .loading
        let cameraName = camera.name
        let start = dayStart
        loadTask = Task { [weak self] in
            guard let self else { return }
            let now = Date()
            do {
                // Route through the interceptor so an expired JWT cookie triggers
                // a re-login + retry (the rest of the app already does this);
                // a successful re-login also refreshes the cookie the recorded
                // HLS player injects, so VOD playback recovers too.
                let recordings = try await interceptor.execute {
                    try await $0.recordings(camera: cameraName, after: start, before: now)
                }
                try Task.checkCancellation()
                guard !recordings.isEmpty else {
                    self.phase = .empty
                    return
                }
                self.footageSpans = FootageScrubberBuilder.mergeSpans(recordings)
                self.footageWindow = start...now
                self.phase = .ready
                // Fetch this camera's day events for the scrubber's orange ticks.
                // NON-FATAL: a failed events fetch must not block the recordings
                // scrubber, so it's wrapped separately and only updates state on
                // success — `phase` is already `.ready` above regardless.
                do {
                    let events = try await interceptor.execute {
                        try await $0.events(cameras: [cameraName], labels: [],
                                            before: now, after: start, limit: 200)
                    }
                    try Task.checkCancellation()
                    self.footageEvents = events.map(TimelineViewModel.timelineEvent(from:))
                } catch is CancellationError {
                    return
                } catch {
                    // Leave footageEvents empty; the scrubber still shows footage + playhead.
                }
            } catch is CancellationError {
                return
            } catch {
                self.phase = .failed("Couldn't load recordings.")
            }
        }
    }

    /// Enter recorded playback at a wall-clock time: build the HLS player on the
    /// first seek, then seek to `date`.
    func seek(to date: Date) {
        guard footageWindow != nil else { return }
        // Clamp the target into the range that actually HAS footage.
        let footageStart = footageSpans.first?.start ?? footageWindow!.lowerBound
        let footageEnd = max(footageSpans.last?.end ?? footageWindow!.upperBound,
                             footageStart.addingTimeInterval(1))
        let target = min(max(date, footageStart), footageEnd)
        // Reuse the current player if the target is inside its VOD window.
        if let range = vodRange, player != nil, target >= range.start, target <= range.end {
            player?.seek(to: target)
            return
        }
        // Build the VOD over a BOUNDED window around the target (≈2h), not the whole
        // footage extent: Frigate's /vod returns 503 on a very large range (its own
        // UI requests small windows). Rebuilds only when scrubbing outside the window.
        let vodStart = max(footageStart, target.addingTimeInterval(-60 * 60))
        let vodEnd = min(footageEnd, max(target.addingTimeInterval(60 * 60),
                                         vodStart.addingTimeInterval(60)))
        player?.stop()
        let vodURL = client.recordingVODURL(camera: camera.name, start: vodStart, end: vodEnd)
        // Build the player already knowing the target time so it lands there on
        // first play, instead of starting at the window's start + dropping the seek.
        player = RecordedPlayer(
            vodURL: vodURL, windowStart: vodStart, windowEnd: vodEnd, initialSeek: target,
            authorizationHeader: client.authorizationHeader)
        vodRange = (vodStart, vodEnd)
    }

    /// The current playback position as a wall-clock time, for the scrubber's
    /// playhead. `nil` until a player exists. Derived from the player's own VOD
    /// window, not `footageWindow`, so it can't drift to midnight.
    var playheadDate: Date? { player?.currentDate }

    /// Drive the during-drag motion preview to `date`. The preview window tracks
    /// the scrubber's zoom `span` — zoomed in → a shorter, finer (less time-
    /// compressed) preview; zoomed out → a broader one — so the preview reflects
    /// what the scrubber is showing. Builds a low-res preview player on first use,
    /// rebuilds when scrubbing outside the window OR when the zoom changes, then
    /// seeks it to the wall-clock fraction. Cheap to call per drag tick.
    func previewSeek(to date: Date, span: TimeInterval) {
        guard footageWindow != nil else { return }
        let footageStart = footageSpans.first?.start ?? footageWindow!.lowerBound
        let footageEnd = max(footageSpans.last?.end ?? footageWindow!.upperBound,
                             footageStart.addingTimeInterval(1))
        let target = min(max(date, footageStart), footageEnd)
        // Reuse the current preview only if the target is still inside it AND the
        // zoom hasn't meaningfully changed — otherwise rebuild at the new resolution.
        if let range = previewRange, let player = previewPlayer,
           target >= range.start, target <= range.end,
           abs(span - previewBuiltSpan) < max(previewBuiltSpan * 0.3, 60) {
            player.seek(toFraction: target.timeIntervalSince(range.start) / range.end.timeIntervalSince(range.start))
            return
        }
        // Window ≈ 1.5× the visible span (headroom to drag without rebuilding),
        // capped at ±90min so Frigate's preview.mp4 stays fast to generate (it 503s
        // / lags on huge ranges, same as /vod).
        let half = min(max(span * 0.75, 5 * 60), 90 * 60)
        let start = max(footageStart, target.addingTimeInterval(-half))
        let end = min(footageEnd, max(target.addingTimeInterval(half), start.addingTimeInterval(60)))
        previewPlayer?.stop()
        let url = client.previewVODURL(camera: camera.name, start: start, end: end)
        let preview = PreviewPlayer(url: url, authorizationHeader: client.authorizationHeader)
        preview.seek(toFraction: target.timeIntervalSince(start) / end.timeIntervalSince(start))
        previewPlayer = preview
        previewRange = (start, end)
        previewBuiltSpan = span
    }

    /// Tear the preview down (drag handed off to full playback, or left recorded).
    func endPreview() {
        previewPlayer?.stop()
        previewPlayer = nil
        previewRange = nil
        previewBuiltSpan = 0
    }

    /// Leave recorded playback — tear the HLS player down so the next entry
    /// starts fresh.
    func stopPlayback() {
        player?.stop()
        player = nil
        vodRange = nil
    }

    func stop() {
        loadTask?.cancel()
        stopPlayback()
        endPreview()
    }
}
