import AVFoundation
import Foundation
import UIKit

@MainActor
final class HLSPlayer: NSObject, StreamPlayer {
    private final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    let url: URL
    let view: UIView

    private let player = AVPlayer()
    private let playerView = PlayerView()
    private var statusObservation: NSKeyValueObservation?
    private var stateContinuation: AsyncStream<StreamState>.Continuation?
    let states: AsyncStream<StreamState>

    init(url: URL) {
        self.url = url
        self.view = playerView
        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        super.init()
        self.stateContinuation = continuation
        playerView.playerLayer.player = player
        playerView.playerLayer.videoGravity = .resizeAspect
        // Transparent so CameraDetailScreen's snapshot fallback shows
        // through between init and first AVPlayer frame — pairs with the
        // RefThumbnail background layer.
        playerView.backgroundColor = .clear
        playerView.playerLayer.backgroundColor = UIColor.clear.cgColor
    }

    func start() {
        stateContinuation?.yield(.connecting)

        // AVPlayer doesn't share HTTPCookieStorage.shared by default. Pull any
        // cookies registered for this host and forward them as a Cookie header
        // so Frigate's auth gate accepts the playlist + segment requests.
        let cookieHeader = HTTPCookieStorage.shared.cookies(for: url)?
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        var headers: [String: String] = [:]
        if let cookieHeader, !cookieHeader.isEmpty {
            headers["Cookie"] = cookieHeader
        }
        let asset = AVURLAsset(
            url: url,
            options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
        )
        let item = AVPlayerItem(asset: asset)

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.stateContinuation?.yield(.playing)
                case .failed:
                    let reason = item.error.map { describeAVError($0) } ?? "HLS playback failed"
                    self.stateContinuation?.yield(.failed(reason: "HLS: \(reason)"))
                default:
                    break
                }
            }
        }
        player.replaceCurrentItem(with: item)
        player.isMuted = true
        player.play()
    }

    func stop() {
        statusObservation?.invalidate()
        statusObservation = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
        stateContinuation?.yield(.idle)
    }

    func setMuted(_ muted: Bool) {
        player.isMuted = muted
    }
}

private func describeAVError(_ error: Error) -> String {
    let ns = error as NSError
    // Surface the meaningful bits instead of NSError's default "(Domain error N.)" template.
    if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
        return "\(ns.localizedDescription) [\(underlying.domain) \(underlying.code)]"
    }
    return "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]"
}
