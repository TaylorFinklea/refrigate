import Foundation

enum FrigateAuthMode: String, Sendable, Equatable {
    case none
    case basic
    case jwt
}

struct FrigateAuth: Sendable {
    let session: HTTPSession

    func detect(serverURL: URL) async throws -> FrigateAuthMode {
        guard let configURL = resolveFrigateURL("/api/config", against: serverURL) else {
            throw FrigateError.invalidURL
        }
        var request = URLRequest(url: configURL, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FrigateError.http(status: -1, body: nil)
        }

        switch http.statusCode {
        case 200..<300:
            // A 200 only confirms a Frigate server if the body decodes as
            // FrigateConfig — otherwise we're talking to a login page / proxy
            // landing / a different app. Treat that as "not a Frigate server"
            // rather than silently classifying it no-auth, which would let setup
            // "succeed" against the wrong host.
            guard let body = try? JSONDecoder().decode(FrigateConfig.self, from: data) else {
                throw FrigateError.decoding("Response at /api/config is not a valid Frigate config")
            }
            return body.authEnabled ? .jwt : .none

        case 401, 403:
            if let challenge = http.value(forHTTPHeaderField: "WWW-Authenticate"),
               challenge.lowercased().hasPrefix("basic") {
                return .basic
            }
            // No Basic challenge: default to .jwt because Frigate's JWT-protected
            // endpoints 401 here without a WWW-Authenticate header. Ambiguous (a
            // non-Frigate host could also 401 without a challenge), but Frigate's
            // API gives no further signal here — see the bug-bash follow-up.
            return .jwt

        default:
            throw FrigateError.http(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }
}
