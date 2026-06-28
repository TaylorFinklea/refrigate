import AVFoundation
import SwiftUI

/// Bare `AVPlayerLayer` host with no default transport controls — the Signal
/// filmstrip scrubber is the only UI. Shared by the full-screen recorded
/// scrubber and the camera-detail surface (which fuses live + recorded).
struct RecordedPlayerLayer: UIViewRepresentable {
    let player: AVPlayer
    var videoGravity: AVLayerVideoGravity = .resizeAspect

    func makeUIView(context: Context) -> UIView {
        let view = PlayerUIView()
        view.playerLayer.player = player
        view.playerLayer.videoGravity = videoGravity
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        (uiView as? PlayerUIView)?.playerLayer.videoGravity = videoGravity
    }

    final class PlayerUIView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}
