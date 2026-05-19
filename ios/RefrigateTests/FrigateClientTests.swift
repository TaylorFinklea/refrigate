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

    @Test func loginReturnsToken() async throws {
        let session = MockHTTPSession { request in
            #expect(request.url?.path == "/api/login")
            #expect(request.httpMethod == "POST")
            let data = #"{"access_token":"jwt-xyz","expires_in":3600}"#.data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (data, response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let result = try await client.login(username: "admin", password: "hunter2")
        #expect(result.accessToken == "jwt-xyz")
        #expect(result.expiresIn == 3600)
    }
}

private final class BundleToken {}
