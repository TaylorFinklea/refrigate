import Foundation

/// Which APNs environment this build's device token belongs to. Debug builds
/// register against Apple's sandbox; release builds against production. The
/// notifier records this per-token so it sends each push to the right host.
enum PushEnvironment {
    static var current: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }
}

/// A failure registering or deregistering a device token with the notifier.
enum PushRegistrationError: Error, Equatable {
    /// The notifier rejected the registration secret (HTTP 401/403).
    case unauthorized
    /// The notifier returned an unexpected HTTP status.
    case server(status: Int)
    /// The notifier couldn't be reached.
    case transport
}

/// Talks to the Plan 2A notifier's device-registration API (`POST`/`DELETE
/// /devices`). Built over `HTTPSession` so it's unit-testable with a mock.
struct PushRegistrationClient: Sendable {
    private let session: HTTPSession

    init(session: HTTPSession = URLSession.shared) {
        self.session = session
    }

    /// `POST {notifierURL}/devices` — registers or refreshes this device's
    /// APNs token so the notifier will push alerts to it.
    func register(token: String, environment: String, notifierURL: URL, secret: String) async throws {
        struct Body: Encodable { let token: String; let environment: String }
        var request = URLRequest(url: notifierURL.appendingPathComponent("devices"))
        request.timeoutInterval = 15
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(secret, forHTTPHeaderField: "X-Registration-Secret")
        request.httpBody = try JSONEncoder().encode(Body(token: token, environment: environment))
        try await sendWithRetry(request)
    }

    /// `DELETE {notifierURL}/devices/{token}` — deregisters on sign-out so the
    /// notifier stops pushing to a device that's no longer signed in.
    func deregister(token: String, notifierURL: URL, secret: String) async throws {
        let url = notifierURL.appendingPathComponent("devices").appendingPathComponent(token)
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.httpMethod = "DELETE"
        request.setValue(secret, forHTTPHeaderField: "X-Registration-Secret")
        try await sendWithRetry(request)
    }

    /// Wraps `send` with 2 retries on transport failures (500ms, then 1s
    /// backoff). Auth/server errors are returned immediately — retrying
    /// won't help, and the user has affordances in Settings to address them.
    private func sendWithRetry(_ request: URLRequest) async throws {
        var attempt = 0
        while true {
            do {
                try await send(request)
                return
            } catch PushRegistrationError.transport {
                attempt += 1
                if attempt >= 3 { throw PushRegistrationError.transport }
                let backoff = UInt64(attempt) * 500_000_000
                try await Task.sleep(nanoseconds: backoff)
            }
        }
    }

    private func send(_ request: URLRequest) async throws {
        let response: URLResponse
        do {
            (_, response) = try await session.data(for: request)
        } catch {
            throw PushRegistrationError.transport
        }
        guard let http = response as? HTTPURLResponse else {
            throw PushRegistrationError.transport
        }
        switch http.statusCode {
        case 200..<300:
            return
        case 401, 403:
            throw PushRegistrationError.unauthorized
        default:
            throw PushRegistrationError.server(status: http.statusCode)
        }
    }
}

extension PushRegistrationClient: DeviceRegistering {}
