import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateClientEventsTests {

    private func eventsFixture() throws -> Data {
        let url = Bundle(for: BundleToken.self).url(forResource: "events", withExtension: "json")
        return try Data(contentsOf: #require(url))
    }

    @Test func eventsRequestHitsApiEventsWithLimit() async throws {
        let json = try eventsFixture()
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (json, response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let events = try await client.events(cameras: [], labels: [], before: nil, after: nil, limit: 50)
        #expect(events.count == 2)

        let url = try #require(session.requests.first?.url)
        #expect(url.path == "/api/events")
        let query = url.query ?? ""
        #expect(query.contains("limit=50"))
    }

    @Test func deleteEventSendsDeleteToEventPath() async throws {
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (Data(#"{"success":true,"message":"deleted"}"#.utf8), response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        try await client.deleteEvent(id: "1715900000.123456-abc123")

        let request = try #require(session.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.path == "/api/events/1715900000.123456-abc123")
    }

    @Test func eventsRequestSerializesFilters() async throws {
        let json = try eventsFixture()
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (json, response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let before = Date(timeIntervalSince1970: 1715900000)
        _ = try await client.events(
            cameras: ["front_door", "backyard"],
            labels: ["person"],
            before: before,
            after: nil,
            limit: 25
        )

        let url = try #require(session.requests.first?.url)
        let query = url.query ?? ""
        #expect(query.contains("cameras=front_door,backyard"))
        #expect(query.contains("labels=person"))
        #expect(query.contains("before=1715900000"))
        #expect(query.contains("limit=25"))
    }
}

private final class BundleToken {}
