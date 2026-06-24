import CryptoKit
import Foundation
import UIKit

struct ThumbnailSnapshot {
    let image: UIImage
    let updatedAt: Date
}

actor ThumbnailService {
    private struct Entry {
        var image: UIImage
        var fetchedAt: Date
    }

    private var cache: [ThumbnailKey: Entry] = [:]
    private var inFlight: [ThumbnailKey: Task<ThumbnailSnapshot, Error>] = [:]
    private let session: HTTPSession
    private let baseURL: URL
    private let freshness: TimeInterval
    /// Soft cap on the per-camera `cache` and `liveness` dictionaries so they
    /// can't grow without bound; the oldest entry is evicted past this size.
    private let maxEntries = 64

    init(session: HTTPSession, baseURL: URL, freshness: TimeInterval = 2) {
        self.session = session
        self.baseURL = baseURL
        self.freshness = freshness
    }

    func image(for key: ThumbnailKey) async throws -> UIImage {
        try await snapshot(for: key).image
    }

    func snapshot(for key: ThumbnailKey) async throws -> ThumbnailSnapshot {
        if let entry = cache[key], Date().timeIntervalSince(entry.fetchedAt) < freshness {
            return ThumbnailSnapshot(image: entry.image, updatedAt: entry.fetchedAt)
        }
        return try await fetch(key)
    }

    func refresh(_ key: ThumbnailKey) async throws -> UIImage {
        try await refreshSnapshot(key).image
    }

    func refreshSnapshot(_ key: ThumbnailKey) async throws -> ThumbnailSnapshot {
        try await fetch(key, force: true)
    }

    /// One-shot fetch + decode of an arbitrary image URL (event snapshots).
    /// Not cached by the camera-keyed cache — events are immutable so the
    /// SwiftUI view's own @State holds the decoded image for its lifetime.
    func imageAtURL(_ url: URL) async throws -> UIImage {
        let request = URLRequest(url: url, timeoutInterval: 10)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: nil)
        }
        guard let raw = UIImage(data: data) else {
            throw FrigateError.decoding("not an image")
        }
        // Force-decode off the main thread (we're on the actor). Otherwise the
        // SwiftUI image view decodes the JPEG on the main thread on first display,
        // which is what hitches the cameras-grid scroll.
        return raw.preparingForDisplay() ?? raw
    }

    /// Per-camera record of the last frame we actually saw change — drives the
    /// live tile's "updated Ns ago" chip so it reflects a CONFIDENT refresh (the
    /// bytes genuinely changed), not a mere fetch attempt. Held here (not in the
    /// view) so the timestamp survives tile recycling when the user taps in and
    /// back out.
    private struct Liveness {
        var digest: SHA256Digest
        var lastChangedAt: Date
    }
    private var liveness: [String: Liveness] = [:]

    /// Like `imageAtURL`, but always bypasses the cache and reports WHEN the
    /// frame's content last actually changed for this camera+size. If the fetched
    /// bytes match the previous frame, the prior `lastChangedAt` is returned
    /// unchanged — so a static or stuck snapshot makes the chip count up (honest)
    /// instead of resetting to "0s" on every poll.
    func liveSnapshot(_ url: URL) async throws -> (image: UIImage, lastChangedAt: Date) {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: nil)
        }
        guard let raw = UIImage(data: data) else {
            throw FrigateError.decoding("not an image")
        }
        // Decode off-main (on the actor) so display doesn't decode the JPEG on the
        // main thread mid-scroll.
        let image = raw.preparingForDisplay() ?? raw
        let key = livenessKey(for: url)
        // SHA-256 of the frame bytes is a collision-free change signal (unlike a
        // seeded Hashable hash), so a genuinely new frame is never mistaken for
        // an unchanged one.
        let digest = SHA256.hash(data: data)
        if let existing = liveness[key], existing.digest == digest {
            return (image, existing.lastChangedAt)
        }
        let now = Date()
        liveness[key] = Liveness(digest: digest, lastChangedAt: now)
        if liveness.count > maxEntries,
           let oldest = liveness.min(by: { $0.value.lastChangedAt < $1.value.lastChangedAt })?.key {
            liveness.removeValue(forKey: oldest)
        }
        return (image, now)
    }

    /// Stable per-camera+size key (path + the `h` size param), ignoring the
    /// `_t` cache-buster so successive polls of the same tile compare correctly.
    /// Host/scheme are intentionally omitted: ThumbnailService is built per-server
    /// (one instance per ConnectedSession), so it is single-origin by construction
    /// and the path is unambiguous within that origin.
    private func livenessKey(for url: URL) -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let height = components?.queryItems?.first { $0.name == "h" }?.value ?? ""
        return "\(url.path)|h=\(height)"
    }

    private func fetch(_ key: ThumbnailKey, force: Bool = false) async throws -> ThumbnailSnapshot {
        if !force, let existing = inFlight[key] {
            return try await existing.value
        }

        let url = thumbnailURL(for: key)
        let task = Task<ThumbnailSnapshot, Error> { [session, url] in
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            request.setValue("no-cache", forHTTPHeaderField: "Pragma")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: nil)
            }
            guard let raw = UIImage(data: data) else {
                throw FrigateError.decoding("not a jpeg")
            }
            // Decode off the main thread so the grid view doesn't decode on display.
            return ThumbnailSnapshot(image: raw.preparingForDisplay() ?? raw, updatedAt: Date())
        }
        // Only non-forced fetches participate in the in-flight dedup map: a forced
        // refresh is meant to bypass coalescing and fetch independently, so it must
        // not overwrite or prematurely clear a concurrent non-forced fetch's entry.
        if !force {
            inFlight[key] = task
        }
        defer { if !force { inFlight[key] = nil } }

        let snapshot = try await task.value
        cache[key] = Entry(image: snapshot.image, fetchedAt: snapshot.updatedAt)
        if cache.count > maxEntries,
           let oldest = cache.min(by: { $0.value.fetchedAt < $1.value.fetchedAt })?.key {
            cache.removeValue(forKey: oldest)
        }
        return snapshot
    }

    private func thumbnailURL(for key: ThumbnailKey) -> URL {
        var components = URLComponents()
        components.path = "/api/\(key.camera)/latest.jpg"
        // ALWAYS attach a globally-unique token — including the first, non-forced
        // load. latest.jpg is mutable, and an upstream reverse proxy / Frigate keyed
        // on the full URL would otherwise replay a previously-cached frame (which
        // made the snapshot rewind ~5 min and crawl forward to live). A UUID is
        // unique across views, sessions, AND app launches — a resetting counter is
        // not — so every request is a guaranteed cache miss. The in-memory `cache`
        // (2s freshness) still dedups rapid re-reads without hitting the network.
        components.queryItems = [URLQueryItem(name: "_refrigate_thumb", value: UUID().uuidString)]
        return URL(string: components.string ?? "/api/\(key.camera)/latest.jpg", relativeTo: baseURL)!
    }
}
