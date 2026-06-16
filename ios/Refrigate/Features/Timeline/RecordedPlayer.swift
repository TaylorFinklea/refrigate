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
    private var statusObservation: NSKeyValueObservation?
    /// Auto-start only on the FIRST ready transition — HLS re-enters
    /// `.readyToPlay` after seeks/stalls, which would otherwise resurrect a
    /// user-initiated pause.
    private var hasStartedPlayback = false

    init(vodURL: URL, windowStart: Date, windowEnd: Date) {
        self.windowStart = windowStart
        self.windowDuration = max(1, windowEnd.timeIntervalSince(windowStart))
        load(vodURL)
    }

    private func load(_ url: URL) {
        // AVPlayer's HLS loader doesn't send HTTPCookieStorage cookies; forward
        // the frigate_token cookie as a header so the auth gate accepts every
        // playlist + .ts segment fetch.
        let cookieHeader = HTTPCookieStorage.shared.cookies(for: url)?
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        var headers: [String: String] = [:]
        if let cookieHeader, !cookieHeader.isEmpty {
            headers["Cookie"] = cookieHeader
        }
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let item = AVPlayerItem(asset: asset)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    guard !self.hasStartedPlayback else { return }
                    self.hasStartedPlayback = true
                    self.state = .playing
                    self.player.play()
                case .failed:
                    self.state = .failed(item.error?.localizedDescription ?? "Recording playback failed")
                default:
                    break
                }
            }
        }
        player.replaceCurrentItem(with: item)
        // The first .readyToPlay starts playback — no eager play() here.
    }

    /// Drives the toggle from `state` (the value the UI's icon reads) so the
    /// button label and action never disagree during buffering.
    func togglePlayPause() {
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
        statusObservation?.invalidate()
        statusObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }
}
