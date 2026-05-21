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

    /// WebSocket URL for go2rtc's WebRTC signaling for a camera. Frigate proxies
    /// go2rtc's WebSocket signaling endpoint at `/live/webrtc/api/ws`. The scheme
    /// flips http→ws and https→wss automatically.
    func webrtcURL(camera: String) -> URL {
        var components = URLComponents(url: http.baseURL, resolvingAgainstBaseURL: false) ?? URLComponents()
        switch components.scheme?.lowercased() {
        case "https": components.scheme = "wss"
        case "http": components.scheme = "ws"
        default: break
        }
        components.path = "/live/webrtc/api/ws"
        components.queryItems = [URLQueryItem(name: "src", value: camera)]
        return components.url ?? URL(string: "wss://\(http.baseURL.host ?? "")/live/webrtc/api/ws?src=\(camera)")!
    }

    /// Fetches events from `/api/events`. Empty `cameras`/`labels` mean "all".
    func events(
        cameras: [String],
        labels: [String],
        before: Date?,
        after: Date?,
        limit: Int
    ) async throws -> [FrigateEvent] {
        var query: [String] = ["limit=\(limit)"]
        if !cameras.isEmpty {
            query.append("cameras=\(cameras.joined(separator: ","))")
        }
        if !labels.isEmpty {
            query.append("labels=\(labels.joined(separator: ","))")
        }
        if let before {
            query.append("before=\(Int(before.timeIntervalSince1970))")
        }
        if let after {
            query.append("after=\(Int(after.timeIntervalSince1970))")
        }
        return try await http.get("/api/events?\(query.joined(separator: "&"))")
    }

    /// Fetches a single event by id from `/api/events/<id>`. Used by the
    /// notification deep-link, where the event may not be in the local cache.
    func event(id: String) async throws -> FrigateEvent {
        try await http.get("/api/events/\(id)")
    }

    /// URL of an event's snapshot still.
    func eventSnapshotURL(id: String) -> URL {
        URL(string: "/api/events/\(id)/snapshot.jpg", relativeTo: http.baseURL)!
    }

    /// URL of an event's recorded clip.
    func eventClipURL(id: String) -> URL {
        URL(string: "/api/events/\(id)/clip.mp4", relativeTo: http.baseURL)!
    }
}
