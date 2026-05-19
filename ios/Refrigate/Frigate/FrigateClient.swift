import Foundation

struct LoginResponse: Decodable, Equatable, Sendable {
    let accessToken: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case expiresIn = "expires_in"
    }
}

struct FrigateClient: Sendable {
    var http: FrigateHTTPClient

    func config() async throws -> FrigateConfig {
        try await http.get("/api/config")
    }

    func cameras() async throws -> [Camera] {
        try await config().cameras
    }

    func login(username: String, password: String) async throws -> LoginResponse {
        struct Body: Encodable { let user: String; let password: String }
        return try await http.post("/api/login", body: Body(user: username, password: password))
    }
}
