import SwiftUI
import UIKit

/// Async snapshot/thumbnail image backed by `ThumbnailService`, with a
/// dark-gradient fallback. Mirrors EventRow's `EventThumbnail` @State + .task
/// load pattern. The image fills its frame (scaledToFill + .clipped); the caller
/// owns the frame and clip shape.
struct SignalSnapshot: View {
    var url: URL?
    var thumbnails: ThumbnailService?
    var fallback: LinearGradient = .signalThumb
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            fallback
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .clipped()
        .task(id: url) {
            await load()
        }
    }

    private func load() async {
        image = nil
        guard let url, let thumbnails else { return }
        let loaded = try? await thumbnails.imageAtURL(url)
        // A url change cancels this task and starts a new one; don't let the
        // stale/cancelled run clobber the newer image.
        guard !Task.isCancelled else { return }
        image = loaded
    }
}

#Preview("SignalSnapshot fallback") {
    VStack(spacing: Spacing.refXL) {
        SignalSnapshot(url: nil, thumbnails: nil)
            .frame(width: 120, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        SignalSnapshot(url: nil, thumbnails: nil)
            .frame(width: 120, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .environment(\.colorScheme, .light)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.signalBg)
}
