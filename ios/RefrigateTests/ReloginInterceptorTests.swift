import Testing
import Foundation
import os
@testable import Refrigate

@MainActor
@Suite struct ReloginInterceptorTests {
    @Test func passesThroughSuccessfulRequests() async throws {
        let session = MockHTTPSession.ok(json: #"{"version":"0.14.0","cameras":{},"auth":{"enabled":true}}"#)
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .frigateLogin(username: "u", password: "p") })

        let config: FrigateConfig = try await interceptor.execute { client in
            try await client.config()
        }

        #expect(config.version == "0.14.0")
        #expect(session.requests.count == 1)
    }

    @Test func reloginsAndRetriesOnUnauthorized() async throws {
        // Stateful mock: first /api/config returns 401; after /api/login is hit,
        // subsequent /api/config calls return 200 with a real body.
        let loggedIn = OSAllocatedUnfairLock(initialState: false)
        let session = MockHTTPSession { request in
            switch request.url?.path {
            case "/api/config":
                if loggedIn.withLock({ $0 }) {
                    let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
                    return (Data(#"{"version":"0.14.0","cameras":{},"auth":{"enabled":true}}"#.utf8), r)
                }
                let r = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: "HTTP/2", headerFields: nil)!
                return (Data(), r)
            case "/api/login":
                loggedIn.withLock { $0 = true }
                let r = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2",
                                        headerFields: ["Set-Cookie": "frigate_token=xyz; HttpOnly"])!
                return (Data("{}".utf8), r)
            default:
                let r = HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: "HTTP/2", headerFields: nil)!
                return (Data(), r)
            }
        }
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .frigateLogin(username: "u", password: "p") })

        let config: FrigateConfig = try await interceptor.execute { client in
            try await client.config()
        }
        #expect(config.version == "0.14.0")
        // Three logical calls: failed config -> login -> retried config.
        #expect(session.requests.count == 3)
    }

    @Test func propagatesSecondUnauthorized() async throws {
        let session = MockHTTPSession { request in
            let status = request.url?.path == "/api/login" ? 200 : 401
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/2",
                                           headerFields: status == 200 ? ["Set-Cookie": "frigate_token=z"] : nil)!
            return (status == 200 ? Data("{}".utf8) : Data(), response)
        }
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .frigateLogin(username: "u", password: "p") })

        await #expect(throws: FrigateError.unauthorized) {
            let _: FrigateConfig = try await interceptor.execute { client in
                try await client.config()
            }
        }
    }

    @Test func doesNotReloginForBasicCredentials() async throws {
        let session = MockHTTPSession.status(401)
        let http = FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        let interceptor = ReloginInterceptor(http: http, credential: { .basic(username: "u", password: "p") })

        await #expect(throws: FrigateError.unauthorized) {
            let _: FrigateConfig = try await interceptor.execute { client in
                try await client.config()
            }
        }
        #expect(session.requests.count == 1)
    }
}
