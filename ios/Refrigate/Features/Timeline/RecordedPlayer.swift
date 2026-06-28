import AVFoundation
import SwiftUI

/// Plays Frigate continuous recordings via the `/vod` HLS stream and seeks
/// within it. HLS (nginx-vod-module) streams + seeks natively, unlike the event
/// `clip.mp4` path (`ClipPlayer`) which must download + re-mux. Cookie auth uses
/// the `AVURLAsset` header-injection pattern (same as `HLSPlayer`) because
/// AVPlayer's HLS loader doesn't read `HTTPCookieStorage`.
///
/// The stream covers `[windowStart, windowEnd]`; player time 0 == windowStart,
/// so a 0...1 scrub fraction maps to a time offset.
@MainActor
@Observable
final class RecordedPlayer {
    enum State: Equatable {
        case loading
        case playing
        case paused
        case failed(String)
    }

    private(set) var state: State = .loading
    let player = AVPlayer()

    private let windowStart: Date
    private let windowDuration: TimeInterval
    /// Wall-clock time to land on at first play — set when the player is built
    /// already knowing the scrubbed time (a seek issued before `.readyToPlay`
    /// is dropped, so the player would otherwise start at the window's start).
    private let initialSeekTarget: Date?
    /// The API's Authorization header (bearer/basic), forwarded to the HLS loader
    /// so /vod auths the same way the rest of the app does.
    private let authorizationHeader: String?
    private var statusObservation: NSKeyValueObservation?
    /// Auto-start only on the FIRST ready transition — HLS re-enters
    /// `.readyToPlay` after seeks/stalls, which would otherwise resurrect a
    /// user-initiated pause.
    private var hasStartedPlayback = false
    /// Set once `stop()` begins so a KVO/time-observer callback already enqueued
    /// onto the main actor can't write stale state onto a torn-down player.
    private var isShutDown = false
    /// 0…1 playback position across the window, advanced by a periodic time
    /// observer so the scrubber playhead tracks playback (not just user drags).
    private(set) var currentFraction: Double = 0
    private var timeObserver: Any?

    /// The current playback position as a wall-clock time, derived from the
    /// player's own window — so a loading/failed player reports the window START,
    /// not whatever `footageWindow` the caller happens to hold.
    var currentDate: Date { windowStart.addingTimeInterval(windowDuration * currentFraction) }

    /// Mute/unmute recorded audio so the camera-detail mute toggle applies to
    /// recordings too — not just the live stream.
    func setMuted(_ muted: Bool) { player.isMuted = muted }

    init(vodURL: URL, windowStart: Date, windowEnd: Date, initialSeek: Date? = nil,
         authorizationHeader: String? = nil) {
        self.windowStart = windowStart
        self.windowDuration = max(1, windowEnd.timeIntervalSince(windowStart))
        self.initialSeekTarget = initialSeek
        self.authorizationHeader = authorizationHeader
        load(vodURL)
    }

    /// Turn AVPlayer's vague top-level error into something actionable: the HLS
    /// error log carries the REAL HTTP status code + the failing playlist/segment
    /// URL, so we can tell exactly why /vod failed (401 vs 404 vs TLS vs a segment
    /// vs the master playlist) instead of just "resource unavailable".
    static func diagnose(_ item: AVPlayerItem) -> String {
        let ns = item.error.map { $0 as NSError }
        var detail = ns.map { "\($0.domain) \($0.code)" } ?? "playback failed"
        if let event = item.errorLog()?.events.last {
            if event.errorStatusCode > 0 {
                let file = event.uri.flatMap { URL(string: $0)?.lastPathComponent } ?? "?"
                detail = "HTTP \(event.errorStatusCode) · \(file) · \(detail)"
            } else if let comment = event.errorComment, !comment.isEmpty {
                detail = "\(comment) · \(detail)"
            }
        }
        return detail
    }

    /// On failure, re-fetch the SAME VOD URL via URLSession.shared (the path the
    /// working API uses) so we see exactly what the server returns to an
    /// authenticated request — 200 + m3u8 (an AVPlayer-specific issue) vs 401 vs an
    /// HTML login redirect vs 404. Surfaced into the error message for diagnosis.
    private func probeVOD(_ url: URL) {
        let auth = authorizationHeader
        Task { @MainActor [weak self] in
            guard let self, !self.isShutDown else { return }
            var request = URLRequest(url: url)
            if let host = url.host {
                let cookie = (HTTPCookieStorage.shared.cookies ?? [])
                    .filter { cookie in
                        let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                        return host == domain || host.hasSuffix("." + domain)
                    }
                    .map { "\($0.name)=\($0.value)" }
                    .joined(separator: "; ")
                if !cookie.isEmpty { request.setValue(cookie, forHTTPHeaderField: "Cookie") }
            }
            if let auth { request.setValue(auth, forHTTPHeaderField: "Authorization") }
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard !self.isShutDown else { return }
                let http = response as? HTTPURLResponse
                let status = http?.statusCode ?? -1
                let server = http?.value(forHTTPHeaderField: "Server") ?? "?"
                let ctype = http?.value(forHTTPHeaderField: "Content-Type") ?? "?"
                let snippet = String(data: data.prefix(50), encoding: .utf8)?
                    .replacingOccurrences(of: "\n", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "binary"
                self.state = .failed("probe HTTP \(status) · srv:\(server) · \(ctype) · \(snippet)")
            } catch {
                guard !self.isShutDown else { return }
                let ns = error as NSError
                self.state = .failed("probe failed · \(ns.domain) \(ns.code)")
            }
        }
    }

    private func load(_ url: URL) {
        // AVPlayer's HLS loader runs outside URLSession.shared, so it sends neither
        // our cookies nor our Authorization header automatically. Inject BOTH (the
        // same carriers the API path uses) onto the asset — they ride along to the
        // master playlist AND every .ts segment fetch — so /vod is authenticated in
        // every mode: the frigate_token cookie (Frigate login) AND the Authorization
        // header (bearer / basic / auth-proxy). Missing the latter was why recorded
        // playback failed "resource unavailable" while the API + Frigate's own app
        // (which both send Authorization) worked.
        var headers: [String: String] = [:]
        // Host-based cookie match rather than cookies(for:), which additionally
        // filters by path + scheme and can silently drop the cookie for /vod.
        if let host = url.host {
            let cookieHeader = (HTTPCookieStorage.shared.cookies ?? [])
                .filter { cookie in
                    let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                    return host == domain || host.hasSuffix("." + domain)
                }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
            if !cookieHeader.isEmpty { headers["Cookie"] = cookieHeader }
        }
        if let authorizationHeader, !authorizationHeader.isEmpty {
            headers["Authorization"] = authorizationHeader
        }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self, !self.isShutDown else { return }
                switch item.status {
                case .readyToPlay:
                    guard !self.hasStartedPlayback else { return }
                    self.hasStartedPlayback = true
                    // Land on the requested start time before the first play() —
                    // a seek issued before the item was ready would have been lost.
                    if let target = self.initialSeekTarget {
                        self.seek(to: target)
                    }
                    self.state = .playing
                    self.player.play()
                case .failed:
                    self.state = .failed(Self.diagnose(item))
                    self.probeVOD(url)
                default:
                    break
                }
            }
        }
        player.replaceCurrentItem(with: item)
        // Advance the scrubber playhead during playback. queue: .main lets us
        // assume main-actor isolation to touch @MainActor state.
        let interval = CMTime(seconds: 0.5, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self, !self.isShutDown else { return }
                self.currentFraction = min(max(time.seconds / self.windowDuration, 0), 1)
            }
        }
        // The first .readyToPlay starts playback — no eager play() here.
    }

    /// Drives the toggle from `state` (the value the UI's icon reads) so the
    /// button label and action never disagree during buffering.
    func togglePlayPause() {
        // Only act while playable. A tap during .loading would pause mid-buffer
        // (then auto-play resurrects it); a tap during .failed would fake a
        // .playing state on an item that can't play.
        guard state == .playing || state == .paused else { return }
        if state == .paused {
            player.play()
            state = .playing
        } else {
            player.pause()
            state = .paused
        }
    }

    /// Seek to a 0...1 position across the recorded window. A small tolerance
    /// lets HLS snap to a nearby keyframe — zero-tolerance per drag-frame causes
    /// janky scrubbing + pending-seek pileup.
    func seek(toFraction fraction: Double) {
        let clamped = min(max(fraction, 0), 1)
        let time = CMTime(seconds: windowDuration * clamped, preferredTimescale: 600)
        let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    /// Seek to a wall-clock time within the window.
    func seek(to date: Date) {
        seek(toFraction: date.timeIntervalSince(windowStart) / windowDuration)
    }

    func stop() {
        isShutDown = true
        if let timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        statusObservation?.invalidate()
        statusObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}
