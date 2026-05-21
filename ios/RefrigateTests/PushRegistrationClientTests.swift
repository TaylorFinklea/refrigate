import Testing
import Foundation
@testable import Refrigate

@Suite struct PushRegistrationClientTests {
    private let notifierURL = URL(string: "https://frig.example.com/notifier")!

    @Test func registerPostsTokenWithSecretHeader() async throws {
        let session = MockHTTPSession.status(200)
        let client = PushRegistrationClient(session: session)

        try await client.register(
            token: "abc123",
            environment: "sandbox",
            notifierURL: notifierURL,
            secret: "s3cret"
        )

        let request = try #require(session.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://frig.example.com/notifier/devices")
        #expect(request.value(forHTTPHeaderField: "X-Registration-Secret") == "s3cret")
        let body = try #require(request.httpBody)
        let decoded = try JSONDecoder().decode([String: String].self, from: body)
        #expect(decoded["token"] == "abc123")
        #expect(decoded["environment"] == "sandbox")
    }

    @Test func registerThrowsUnauthorizedOn401() async {
        let client = PushRegistrationClient(session: MockHTTPSession.status(401))
        await #expect(throws: PushRegistrationError.unauthorized) {
            try await client.register(
                token: "t", environment: "sandbox", notifierURL: notifierURL, secret: "wrong"
            )
        }
    }

    @Test func registerThrowsServerErrorOnUnexpectedStatus() async {
        let client = PushRegistrationClient(session: MockHTTPSession.status(500))
        await #expect(throws: PushRegistrationError.server(status: 500)) {
            try await client.register(
                token: "t", environment: "sandbox", notifierURL: notifierURL, secret: "s"
            )
        }
    }

    @Test func deregisterDeletesTokenPath() async throws {
        let session = MockHTTPSession.status(200)
        let client = PushRegistrationClient(session: session)

        try await client.deregister(token: "abc123", notifierURL: notifierURL, secret: "s3cret")

        let request = try #require(session.requests.first)
        #expect(request.httpMethod == "DELETE")
        #expect(request.url?.absoluteString == "https://frig.example.com/notifier/devices/abc123")
        #expect(request.value(forHTTPHeaderField: "X-Registration-Secret") == "s3cret")
    }

    @Test func environmentIsSandboxInDebugBuilds() {
        // The test bundle is always compiled in the debug configuration.
        #expect(PushEnvironment.current == "sandbox")
    }
}
