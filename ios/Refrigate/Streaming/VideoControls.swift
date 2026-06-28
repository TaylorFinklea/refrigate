import SwiftUI

/// Pinch-to-zoom + pan wrapper, clamped to `[1, maxScale]`. Used for the
/// fullscreen live view, where reading a plate or a face needs to enlarge a
/// region. Pan is enabled only while zoomed in; double-tap toggles 2× / fit.
struct ZoomableContainer<Content: View>: View {
    var maxScale: CGFloat = 5
    // When set, the content is given this aspect ratio. With `fillWhenZoomed`, the
    // surface shows the full frame at rest (.fit, letterboxed) and crops to FILL the
    // view the moment you zoom in (.fill) — no black bars while zoomed.
    var aspectRatio: CGFloat? = nil
    var fillWhenZoomed: Bool = false
    // Zoom + pan are EXTERNAL bindings so one transform can be shared across the
    // camera-detail surfaces (live / recorded / preview) — pinch into a spot and
    // scrubbing keeps you zoomed there.
    @Binding var scale: CGFloat
    @Binding var offset: CGSize
    @ViewBuilder var content: () -> Content

    @GestureState private var gestureScale: CGFloat = 1
    @GestureState private var gestureOffset: CGSize = .zero

    var body: some View {
        let liveScale = min(max(scale * gestureScale, 1), maxScale)
        // Past 1× → fill the view (crop the 16:9's edges); at rest → fit (full frame).
        let mode: ContentMode = (fillWhenZoomed && liveScale > 1.001) ? .fill : .fit
        Group {
            if let aspectRatio {
                content().aspectRatio(aspectRatio, contentMode: mode)
            } else {
                content()
            }
        }
            .scaleEffect(liveScale)
            .offset(x: offset.width + gestureOffset.width, y: offset.height + gestureOffset.height)
            .gesture(
                MagnificationGesture()
                    .updating($gestureScale) { value, state, _ in state = value }
                    .onEnded { value in
                        scale = min(max(scale * value, 1), maxScale)
                        if scale <= 1 {
                            offset = .zero
                        } else {
                            // Re-clamp the existing pan offset to the new (smaller
                            // after a zoom-out) limit so it can't stay beyond it.
                            let limit = 250 * (scale - 1)
                            offset.width = min(max(offset.width, -limit), limit)
                            offset.height = min(max(offset.height, -limit), limit)
                        }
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
