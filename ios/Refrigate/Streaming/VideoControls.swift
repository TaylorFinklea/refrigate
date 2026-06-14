import SwiftUI
import AVKit

/// `AVPlayerViewController` wrapper — gives the event clip a native fullscreen
/// button and a scrubber that the SwiftUI `VideoPlayer` does not expose.
/// Picture-in-Picture is intentionally OFF: it requires the `audio`
/// `UIBackgroundMode`, which this security-camera app doesn't declare, so
/// enabling it would only ship a dead control.
struct ClipPlayerView: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = false
        controller.videoGravity = .resizeAspect
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}

/// Pinch-to-zoom + pan wrapper, clamped to `[1, maxScale]`. Used for the
/// fullscreen live view, where reading a plate or a face needs to enlarge a
/// region. Pan is enabled only while zoomed in; double-tap toggles 2× / fit.
struct ZoomableContainer<Content: View>: View {
    var maxScale: CGFloat = 5
    @ViewBuilder var content: () -> Content

    @State private var scale: CGFloat = 1
    @GestureState private var gestureScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var gestureOffset: CGSize = .zero

    var body: some View {
        let liveScale = min(max(scale * gestureScale, 1), maxScale)
        content()
            .scaleEffect(liveScale)
            .offset(x: offset.width + gestureOffset.width, y: offset.height + gestureOffset.height)
            .gesture(
                MagnificationGesture()
                    .updating($gestureScale) { value, state, _ in state = value }
                    .onEnded { value in
                        scale = min(max(scale * value, 1), maxScale)
                        if scale <= 1 { offset = .zero }
                    }
            )
            .simultaneousGesture(
                DragGesture()
                    .updating($gestureOffset) { value, state, _ in
                        if scale > 1 { state = value.translation }
                    }
                    .onEnded { value in
                        guard scale > 1 else { return }
                        offset.width += value.translation.width
                        offset.height += value.translation.height
                        // Loose clamp so zoomed content can't be flung fully
                        // off-screen (scales with zoom so more zoom allows more pan).
                        let limit = 250 * (scale - 1)
                        offset.width = min(max(offset.width, -limit), limit)
                        offset.height = min(max(offset.height, -limit), limit)
                    }
            )
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if scale > 1 {
                        scale = 1
                        offset = .zero
                    } else {
                        scale = 2
                    }
                }
            }
    }
}
