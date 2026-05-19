import AVFoundation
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
    }

    func start() {
        stateContinuation?.yield(.connecting)
        let item = AVPlayerItem(url: url)
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.stateContinuation?.yield(.playing)
                case .failed:
                    self.stateContinuation?.yield(.failed(reason: item.error?.localizedDescription ?? "playback failed"))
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
