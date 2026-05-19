import Foundation

enum FrigateAuthMode: String, Sendable, Equatable {
    case none
    case basic
    case jwt
}

struct FrigateAuth: Sendable {
    let session: HTTPSession

    func detect(serverURL: URL) async throws -> FrigateAuthMode {
        let configURL = URL(string: "/api/config", relativeTo: serverURL)!
        var request = URLRequest(url: configURL, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FrigateError.http(status: -1, body: nil)
        }

        switch http.statusCode {
        case 200..<300:
            if let body = try? JSONDecoder().decode(FrigateConfig.self, from: data), body.authEnabled {
                return .jwt
            }
            return .none

        case 401, 403:
            if let challenge = http.value(forHTTPHeaderField: "WWW-Authenticate"),
               challenge.lowercased().hasPrefix("basic") {
                return .basic
            }
            return .jwt

        default:
            throw FrigateError.http(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }
}
