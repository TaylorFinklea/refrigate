import Testing
import Foundation
import UIKit
@testable import Refrigate

@Suite struct ThumbnailServiceTests {

    private func jpegData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4))
        let image = renderer.image { ctx in
            UIColor.red.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        return image.jpegData(compressionQuality: 0.8)!
    }

    @Test func fetchesAndCachesImage() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        let image = try await service.image(for: ThumbnailKey(camera: "cam"))
        #expect(image.size.width > 0)

        let initialRequests = session.requests.count
        _ = try await service.image(for: ThumbnailKey(camera: "cam"))
        #expect(session.requests.count == initialRequests)
    }

    @Test func refreshFetchesEvenIfCached() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        _ = try await service.image(for: ThumbnailKey(camera: "cam"))
        let firstCount = session.requests.count
        _ = try await service.refresh(ThumbnailKey(camera: "cam"))
        #expect(session.requests.count == firstCount + 1)
    }

    @Test func snapshotCarriesCachedFetchTime() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        let first = try await service.snapshot(for: ThumbnailKey(camera: "cam"))
        let second = try await service.snapshot(for: ThumbnailKey(camera: "cam"))

        #expect(first.updatedAt == second.updatedAt)
        #expect(session.requests.count == 1)
    }

    @Test func refreshSnapshotCarriesRefreshTime() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        let first = try await service.snapshot(for: ThumbnailKey(camera: "cam"))
        let second = try await service.refreshSnapshot(ThumbnailKey(camera: "cam"))

        #expect(second.updatedAt >= first.updatedAt)
        #expect(session.requests.count == 2)
    }

    @Test func thumbnailFetchesBypassURLCache() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        _ = try await service.image(for: ThumbnailKey(camera: "cam"))

        let request = try #require(session.requests.first)
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
        #expect(request.value(forHTTPHeaderField: "Cache-Control") == "no-cache")
        #expect(request.value(forHTTPHeaderField: "Pragma") == "no-cache")
    }

    @Test func liveFetchesUseUniqueCacheBustingTokens() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        _ = try await service.refresh(ThumbnailKey(camera: "cam"))
        _ = try await service.refresh(ThumbnailKey(camera: "cam"))

        let queries = session.requests.compactMap(\.url?.query)
        #expect(session.requests.compactMap(\.url?.path) == ["/api/cam/latest.jpg", "/api/cam/latest.jpg"])
        // Every live fetch carries a token, and the tokens are UNIQUE per request
        // (UUIDs, not a resetting counter) — so an upstream proxy / Frigate can
        // never replay a previously-cached frame across requests or app launches.
        #expect(queries.count == 2)
        #expect(queries.allSatisfy { $0.hasPrefix("_refrigate_thumb=") })
        #expect(Set(queries).count == 2)
    }

    @Test func firstNonForcedFetchIsAlsoCacheBusted() async throws {
        let session = MockHTTPSession.ok(jpegData: jpegData(), url: URL(string: "https://frigate.local/api/cam/latest.jpg")!)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        _ = try await service.image(for: ThumbnailKey(camera: "cam"))

        // The initial (non-forced) load must carry a token too: the bare,
        // query-less latest.jpg is the most proxy-cacheable URL and was the source
        // of the stale ~5-min-old first frame the user saw on opening a camera.
        let query = try #require(session.requests.first?.url?.query)
        #expect(query.hasPrefix("_refrigate_thumb="))
    }

    @Test func surfacesHTTPFailures() async throws {
        let session = MockHTTPSession.status(503)
        let service = ThumbnailService(session: session, baseURL: URL(string: "https://frigate.local")!)

        await #expect(throws: (any Error).self) {
            _ = try await service.image(for: ThumbnailKey(camera: "cam"))
        }
    }
}

extension MockHTTPSession {
    /// Convenience for thumbnail tests: respond with a JPEG payload for any request.
    static func ok(jpegData: Data, url: URL) -> MockHTTPSession {
        MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url ?? url, statusCode: 200, httpVersion: "HTTP/2",
                                           headerFields: ["Content-Type": "image/jpeg"])!
            return (jpegData, response)
        }
    }
}
