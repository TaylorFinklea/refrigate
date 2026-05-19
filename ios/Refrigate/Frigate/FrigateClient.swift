import Foundation

struct FrigateClient: Sendable {
    var http: FrigateHTTPClient

    func config() async throws -> FrigateConfig {
        try await http.get("/api/config")
    }

    func cameras() async throws -> [Camera] {
        try await config().cameras
    }

    /// Performs Frigate's JWT login. Frigate responds with HTTP 200 and sets the JWT in an
    /// `httponly` cookie named `frigate_token`; the response body is empty or `{}`. We don't
    /// extract a token — URLSession's `HTTPCookieStorage` captures the cookie automatically
    /// and includes it on subsequent requests to the same host.
    func login(username: String, password: String) async throws {
        struct Body: Encodable { let user: String; let password: String }
        try await http.post("/api/login", body: Body(user: username, password: password))
    }

    /// URL of the latest snapshot JPEG for a camera. Refreshes whenever Frigate
    /// processes a new frame.
    func snapshotURL(camera: String) -> URL {
        URL(string: "/api/\(camera)/latest.jpg", relativeTo: http.baseURL)!
    }

    /// URL of the master HLS playlist for a camera.
    func hlsURL(camera: String) -> URL {
        URL(string: "/api/\(camera)/master.m3u8", relativeTo: http.baseURL)!
    }

    /// URL of the go2rtc WebRTC offer/answer endpoint for a camera.
    func webrtcURL(camera: String) -> URL {
        URL(string: "/live/webrtc/api/webrtc?src=\(camera)", relativeTo: http.baseURL)!
    }
}
