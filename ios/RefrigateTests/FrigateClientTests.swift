import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateClientTests {

    private func loadConfigFixture() throws -> Data {
        let url = Bundle(for: BundleToken.self).url(forResource: "config", withExtension: "json")
        return try Data(contentsOf: #require(url))
    }

    @Test func loadsCamerasFromConfig() async throws {
        let json = try loadConfigFixture()
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (json, response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let cameras = try await client.cameras()
        #expect(cameras.count == 2)
        #expect(cameras.map(\.name).sorted() == ["backyard", "front_door"])
    }

    @Test func loginSucceedsForCookieBasedResponse() async throws {
        // Frigate's /api/login returns 200 with an empty body and a Set-Cookie header
        // containing the JWT. We don't parse the body — success is signaled by the status.
        let session = MockHTTPSession { request in
            #expect(request.url?.path == "/api/login")
            #expect(request.httpMethod == "POST")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/2",
                headerFields: ["Set-Cookie": "frigate_token=jwt-xyz; HttpOnly; Path=/"]
            )!
            return (Data("{}".utf8), response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        try await client.login(username: "admin", password: "hunter2")
        #expect(session.requests.count == 1)
    }

    @Test func loginRejectsBadCredentials() async throws {
        let session = MockHTTPSession.status(401, body: "bad credentials")
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        await #expect(throws: FrigateError.unauthorized) {
            try await client.login(username: "admin", password: "wrong")
        }
    }
}

private final class BundleToken {}
