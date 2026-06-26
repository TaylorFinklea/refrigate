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
        // Build the VOD over the range that actually HAS footage — not the whole
        // day. A range that begins before the first recording (e.g. the hours past
        // a short retention window) makes Frigate's /vod fail "resource
        // unavailable". The target is clamped into that range too, so scrubbing
        // into a no-footage zone lands on the nearest footage instead of erroring.
        let vodStart = footageSpans.first?.start ?? footageWindow!.lowerBound
        let vodEnd = max(footageSpans.last?.end ?? footageWindow!.upperBound,
                         vodStart.addingTimeInterval(1))
        let target = min(max(date, vodStart), vodEnd)
        if player == nil {
            let vodURL = client.recordingVODURL(camera: camera.name, start: vodStart, end: vodEnd)
            // Build the player already knowing the target time so it lands there on
            // first play, instead of starting at the window's start + dropping the seek.
            player = RecordedPlayer(
                vodURL: vodURL, windowStart: vodStart, windowEnd: vodEnd, initialSeek: target,
                authorizationHeader: client.authorizationHeader)
        } else {
            player?.seek(to: target)
        }
    }

    /// The current playback position as a wall-clock time, for the scrubber's
    /// playhead. `nil` until a player exists. Derived from the player's own VOD
    /// window, not `footageWindow`, so it can't drift to midnight.
    var playheadDate: Date? { player?.currentDate }

    /// Leave recorded playback — tear the HLS player down so the next entry
    /// starts fresh.
    func stopPlayback() {
        player?.stop()
        player = nil
    }

    func stop() {
        loadTask?.cancel()
        stopPlayback()
    }
}
