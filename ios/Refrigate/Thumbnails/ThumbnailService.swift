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
    private var cacheBuster = 0
    private let session: HTTPSession
    private let baseURL: URL
    private let freshness: TimeInterval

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
        guard let image = UIImage(data: data) else {
            throw FrigateError.decoding("not an image")
        }
        return image
    }

    private func fetch(_ key: ThumbnailKey, force: Bool = false) async throws -> ThumbnailSnapshot {
        if !force, let existing = inFlight[key] {
            return try await existing.value
        }

        let url = thumbnailURL(for: key, cacheBusting: force)
        let task = Task<ThumbnailSnapshot, Error> { [session, url] in
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
            request.setValue("no-cache", forHTTPHeaderField: "Pragma")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: nil)
            }
            guard let image = UIImage(data: data) else {
                throw FrigateError.decoding("not a jpeg")
            }
            return ThumbnailSnapshot(image: image, updatedAt: Date())
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        let snapshot = try await task.value
        cache[key] = Entry(image: snapshot.image, fetchedAt: snapshot.updatedAt)
        return snapshot
    }

    private func thumbnailURL(for key: ThumbnailKey, cacheBusting: Bool) -> URL {
        var components = URLComponents()
        components.path = "/api/\(key.camera)/latest.jpg"
        if cacheBusting {
            cacheBuster += 1
            components.queryItems = [
                URLQueryItem(name: "_refrigate_thumb", value: "\(cacheBuster)")
            ]
        }
        return URL(string: components.string ?? "/api/\(key.camera)/latest.jpg", relativeTo: baseURL)!
    }
}
