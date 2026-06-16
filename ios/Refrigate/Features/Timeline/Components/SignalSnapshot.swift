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
    /// When set (>0), the image reloads on this interval — for live camera tiles.
    /// Static event snapshots leave it nil (one-shot).
    var refreshInterval: TimeInterval? = nil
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
        .task(id: url) { await run() }
    }

    private func run() async {
        image = nil
        await reload(bust: 0)
        guard let refreshInterval, refreshInterval > 0 else { return }
        var tick = 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(refreshInterval))
            guard !Task.isCancelled else { break }
            tick += 1
            await reload(bust: tick)
        }
    }

    private func reload(bust: Int) async {
        guard let url, let thumbnails else { return }
        // Cache-bust refreshes so Frigate's latest.jpg returns a fresh frame
        // rather than a cached one (the initial load uses the bare URL).
        let target = bust == 0 ? url
            : url.appending(queryItems: [URLQueryItem(name: "_t", value: "\(bust)")])
        let loaded = try? await thumbnails.imageAtURL(target)
        // A url change cancels this task; don't let a stale run clobber.
        guard !Task.isCancelled else { return }
        // Initial load commits even nil (clears a stale image on url change);
        // a refresh keeps the prior frame if the fetch blipped.
        if bust == 0 || loaded != nil { image = loaded }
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
