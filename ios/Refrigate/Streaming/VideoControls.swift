import SwiftUI

/// Pinch-to-zoom + pan wrapper, clamped to `[1, maxScale]`. Used for the
/// fullscreen live view, where reading a plate or a face needs to enlarge a
/// region. Pan is enabled only while zoomed in; double-tap toggles 2× / fit.
struct ZoomableContainer<Content: View>: View {
    var maxScale: CGFloat = 5
    // When set, the content is laid out at this aspect ratio (.fit — full frame
    // at rest). With `fillWhenZoomed`, double-tap eases to exactly FILL the view
    // (crop the 16:9 edges) and pinch reaches the same fill scale smoothly — the
    // zoom is one continuous scale, so there's no abrupt fit→fill snap.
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
        GeometryReader { geo in
            // The scale at which the .fit content exactly fills (covers) the view.
            let fillScale = coverScale(for: geo.size)
            let liveScale = min(max(scale * gestureScale, 1), maxScale)
            Group {
                if let aspectRatio {
                    content().aspectRatio(aspectRatio, contentMode: .fit)
                } else {
                    content()
                }
            }
            .scaleEffect(liveScale)
            .offset(x: offset.width + gestureOffset.width, y: offset.height + gestureOffset.height)
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .gesture(
                MagnificationGesture()
                    .updating($gestureScale) { value, state, _ in state = value }
                    .onEnded { value in
                        scale = min(max(scale * value, 1), maxScale)
                        if scale <= 1 { offset = .zero } else { clampOffset() }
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
                        clampOffset()
                    }
            )
            // Double-tap toggles the full frame ↔ a screen-FILLING zoom (or 2× when
            // there's no fill target, e.g. fullscreen). Animated, so it eases in.
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.25)) {
                    if scale > 1.05 {
                        scale = 1
                        offset = .zero
                    } else {
                        scale = fillScale > 1.05 ? fillScale : 2
                    }
                }
            }
        }
    }

    /// The scale at which the `.fit`-laid-out content covers (fills) `size` for
    /// `aspectRatio` — i.e. the zoom that removes the letterbox bars. 1 when fill
    /// isn't requested (the content keeps its own aspect/no fill target).
    private func coverScale(for size: CGSize) -> CGFloat {
        guard fillWhenZoomed, let aspectRatio, size.width > 0, size.height > 0 else { return 1 }
        let fitW = min(size.width, size.height * aspectRatio)
        let fitH = fitW / aspectRatio
        return min(max(max(size.width / fitW, size.height / fitH), 1), maxScale)
    }

    /// Loose pan clamp scaled by zoom so content can't be flung fully off-screen.
    private func clampOffset() {
        let limit = 250 * (scale - 1)
        offset.width = min(max(offset.width, -limit), limit)
        offset.height = min(max(offset.height, -limit), limit)
    }
}
