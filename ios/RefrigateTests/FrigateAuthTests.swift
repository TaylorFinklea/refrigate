import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateAuthTests {

    @Test func detectsNoAuthWhenConfigIsPublic() async throws {
        let session = MockHTTPSession { request in
            #expect(request.url?.path == "/api/config")
            let data = #"{"version":"0.14.0","cameras":{},"auth":{"enabled":false}}"#.data(using: .utf8)!
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (data, response)
        }
        let detector = FrigateAuth(session: session)
        let mode = try await detector.detect(serverURL: URL(string: "https://frigate.local")!)
        #expect(mode == .none)
    }

    @Test func detectsJWTAuthWhenConfigIs401() async throws {
        let session = MockHTTPSession.status(401)
        let detector = FrigateAuth(session: session)
        let mode = try await detector.detect(serverURL: URL(string: "https://frigate.local")!)
        #expect(mode == .jwt)
    }

    @Test func detectsBasicAuthWhenWWWAuthenticateHeaderSent() async throws {
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: "HTTP/2",
                headerFields: ["WWW-Authenticate": #"Basic realm="frigate""#]
            )!
            return (Data(), response)
        }
        let detector = FrigateAuth(session: session)
        let mode = try await detector.detect(serverURL: URL(string: "https://frigate.local")!)
        #expect(mode == .basic)
    }
}
