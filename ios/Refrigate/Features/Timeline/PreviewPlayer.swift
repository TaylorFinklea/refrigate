import AVFoundation
import Foundation

/// A lightweight, muted, PAUSED player over Frigate's low-res motion-preview MP4
/// (`/api/<cam>/start/.../end/.../preview.mp4`). It exists only to give a fast
/// visual as the user drags the scrubber: we seek it to the finger position
/// instead of streaming/seeking the full-res HLS recording (which is far too slow
/// to scrub). Mirrors `RecordedPlayer`'s cookie + Authorization header injection so
/// it authenticates exactly like the rest of the app.
///
/// Seeking is by FRACTION of the preview's own (time-compressed) duration — the
/// preview MP4 packs the whole wall-clock range into a few seconds, so a
/// wall-clock fraction maps to that fraction of the clip's real duration.
@MainActor
@Observable
final class PreviewPlayer {
    enum State: Equatable {
        case loading
        /// Decodable; carries the clip's own (compressed) duration in seconds.
        case ready(Double)
        case failed(String)
    }

    let player = AVPlayer()
    private(set) var state: State = .loading
    /// The overlay shows the preview only when this is true, so a loading/failed
    /// preview never paints black.
    var isReady: Bool { if case .ready = state { return true }; return false }

    private var isShutDown = false
    private var statusObservation: NSKeyValueObservation?
    /// A seek requested before the item was ready — applied on `.readyToPlay`.
    private var pendingFraction: Double?

    init(url: URL, authorizationHeader: String?) {
        var headers: [String: String] = [:]
        // Same dual-auth as RecordedPlayer: host-matched cookie + Authorization.
        if let host = url.host {
            let cookie = (HTTPCookieStorage.shared.cookies ?? [])
                .filter { cookie in
                    let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
                    return host == domain || host.hasSuffix("." + domain)
                }
                .map { "\($0.name)=\($0.value)" }
                .joined(separator: "; ")
            if !cookie.isEmpty { headers["Cookie"] = cookie }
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
                    self.state = .ready(item.duration.isNumeric ? item.duration.seconds : 0)
                    if let fraction = self.pendingFraction {
                        self.pendingFraction = nil
                        self.seek(toFraction: fraction)
                    }
                case .failed:
                    self.state = .failed(Self.diagnose(item))
                default:
                    break
                }
            }
        }
        player.isMuted = true
        player.replaceCurrentItem(with: item)
    }

    /// Seek to `fraction` (0…1) of the preview's own duration. Coarse tolerance so
    /// rapid drag seeks stay responsive; queued until ready if the item is loading.
    func seek(toFraction fraction: Double) {
        guard !isShutDown else { return }
        let clamped = min(max(fraction, 0), 1)
        guard isReady, let item = player.currentItem,
              item.duration.isNumeric, item.duration.seconds > 0 else {
            pendingFraction = clamped
            return
        }
        let time = CMTime(seconds: clamped * item.duration.seconds, preferredTimescale: 600)
        let tolerance = CMTime(seconds: 0.05, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance)
    }

    func stop() {
        isShutDown = true
        statusObservation?.invalidate()
        statusObservation = nil
        player.replaceCurrentItem(with: nil)
    }

    /// AVPlayer's top-level error is vague; the HLS/HTTP error log carries the real
    /// status + failing URL. Mirrors RecordedPlayer.diagnose so a failed preview is
    /// debuggable on device (HTTP 503 vs 404 vs auth) rather than just "failed".
    static func diagnose(_ item: AVPlayerItem) -> String {
        let ns = item.error.map { $0 as NSError }
        var detail = ns.map { "\($0.domain) \($0.code)" } ?? "failed"
        if let event = item.errorLog()?.events.last, event.errorStatusCode > 0 {
            let file = event.uri.flatMap { URL(string: $0)?.lastPathComponent } ?? "?"
            detail = "HTTP \(event.errorStatusCode) · \(file) · \(detail)"
        }
        return detail
    }
}
