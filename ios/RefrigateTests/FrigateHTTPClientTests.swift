import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateHTTPClientTests {

    @Test func getReturnsDecodedJSON() async throws {
        let session = MockHTTPSession.ok(json: #"{"version":"0.14.0"}"#)
        let client = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)

        struct Body: Decodable, Equatable { let version: String }
        let body: Body = try await client.get("/api/version")

        #expect(body == Body(version: "0.14.0"))
        #expect(session.requests.first?.url?.absoluteString == "https://frigate.local/api/version")
        #expect(session.requests.first?.httpMethod == "GET")
    }

    @Test func mapsUnauthorizedStatusToTypedError() async throws {
        let session = MockHTTPSession.status(401, body: "nope")
        let client = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)

        struct Body: Decodable { let version: String }
        await #expect(throws: FrigateError.unauthorized) {
            let _: Body = try await client.get("/api/version")
        }
    }

    @Test func mapsNotFoundStatusToTypedError() async throws {
        let session = MockHTTPSession.status(404)
        let client = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)

        struct Body: Decodable { let x: Int }
        await #expect(throws: FrigateError.notFound) {
            let _: Body = try await client.get("/api/missing")
        }
    }

    @Test func includesBearerTokenWhenAuthHeaderSet() async throws {
        let session = MockHTTPSession.ok(json: #"{"version":"x"}"#)
        var client = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        client.authorization = .bearer("jwt-token-123")

        struct Body: Decodable { let version: String }
        let _: Body = try await client.get("/api/version")

        let header = session.requests.first?.value(forHTTPHeaderField: "Authorization")
        #expect(header == "Bearer jwt-token-123")
    }
}
