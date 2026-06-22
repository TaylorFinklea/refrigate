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
    /// Surfaces the time a fresh frame was last fetched, so the caller can show an
    /// "updated Ns ago" chip. Cleared on a url change, set on each successful load.
    var lastUpdatedAt: Binding<Date?>? = nil
    /// Request a downscaled frame (Frigate `latest.jpg?h=`) sized to the tile, so a
    /// 5s poll fetches a small image instead of the full camera frame — faster
    /// updates + far less bandwidth. nil → full resolution (event snapshots).
    var maxHeight: Int? = nil
    @State private var image: UIImage?
    /// The `lastChangedAt` of the frame last written to the disk cache, so we only
    /// re-write when the content actually changed (not on every poll).
    @State private var lastStoredChange: Date?

    /// Cold-start disk-cache key (live tiles only, flag-gated). Uses the FULL
    /// origin (scheme+host+port) — not just host — so two deployments on the same
    /// host can't return each other's frames, plus the size so the cached frame
    /// matches the displayed downscale.
    private var diskKey: String? {
        guard FeatureFlags.coldStartCache, (refreshInterval ?? 0) > 0, let url else { return nil }
        let port = url.port.map { ":\($0)" } ?? ""
        return "\(url.scheme ?? "")://\(url.host ?? "")\(port)\(url.path)|h=\(maxHeight ?? 0)"
    }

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
        lastUpdatedAt?.wrappedValue = nil
        lastStoredChange = nil
        // Cold-start cache (flag-gated, live tiles): show the last-known frame
        // from disk immediately so launch renders the grid instead of blank
        // tiles; the reload below refreshes it (and keeps it if the fetch fails).
        if let diskKey, let cached = await ThumbnailDiskCache.shared.image(forKey: diskKey) {
            image = cached
        }
        let isLive = (refreshInterval ?? 0) > 0
        // Live tiles bust even the first load so a stale URLCache copy of
        // latest.jpg can't linger until the first timed refresh; static event
        // snapshots use the bare (cacheable) URL since they're immutable.
        await reload(bust: isLive ? 1 : 0, isInitial: true)
        guard isLive, let refreshInterval else { return }
        var tick = 1
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(refreshInterval))
            guard !Task.isCancelled else { break }
            tick += 1
            await reload(bust: tick, isInitial: false)
        }
    }

    private func reload(bust: Int, isInitial: Bool) async {
        guard let url, let thumbnails else { return }
        // Downscale to the tile size and cache-bust refreshes so Frigate's
        // latest.jpg returns a small, fresh frame (bust 0 + no maxHeight = the
        // bare, cacheable URL for static event snapshots).
        var items: [URLQueryItem] = []
        if let maxHeight { items.append(URLQueryItem(name: "h", value: "\(maxHeight)")) }
        if bust != 0 { items.append(URLQueryItem(name: "_t", value: "\(bust)")) }
        let target = items.isEmpty ? url : url.appending(queryItems: items)

        guard (refreshInterval ?? 0) > 0 else {
            // Static event snapshot: one-shot, immutable; no freshness chip.
            let loaded = try? await thumbnails.imageAtURL(target)
            guard !Task.isCancelled else { return }
            if isInitial || loaded != nil { image = loaded }
            return
        }

        // Live tile: the chip's time is the CONFIDENT last refresh (when the
        // bytes actually changed), tracked by the service so it survives tile
        // recycling — not "now" on every poll.
        if let result = try? await thumbnails.liveSnapshot(target) {
            guard !Task.isCancelled else { return }
            image = result.image
            lastUpdatedAt?.wrappedValue = result.lastChangedAt
            // Persist only when the frame actually changed (liveSnapshot reports
            // the confident last-change time), so a static camera isn't re-encoded
            // and re-written to disk on every 5s poll.
            if let diskKey, result.lastChangedAt != lastStoredChange {
                lastStoredChange = result.lastChangedAt
                await ThumbnailDiskCache.shared.store(result.image, forKey: diskKey)
            }
        }
        // On an initial-load failure we keep whatever is showing: nil (the prior
        // url's image was cleared at run() start) or, with the cold-start cache
        // on, the disk frame — so a launch with no network still shows the
        // last-known thumbnail instead of going blank. (Flag off: image is
        // already nil here, so this is behaviourally identical to before.)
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
