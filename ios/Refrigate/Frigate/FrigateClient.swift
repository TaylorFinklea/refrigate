import Foundation

struct FrigateClient: Sendable {
    var http: FrigateHTTPClient

    /// The Authorization header the API sends, exposed so the recorded-HLS player
    /// signs /vod requests with the same credentials (bearer/basic).
    var authorizationHeader: String? { http.authorizationHeader }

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
        resolveFrigateURL("/api/\(camera)/latest.jpg", against: http.baseURL)!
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
    /// Builds the query via URLComponents so camera or label names with
    /// spaces, commas, or other reserved characters are percent-encoded
    /// correctly instead of producing a malformed URL.
    func events(
        cameras: [String],
        labels: [String],
        before: Date?,
        after: Date?,
        limit: Int
    ) async throws -> [FrigateEvent] {
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: "\(limit)")]
        if !cameras.isEmpty {
            items.append(URLQueryItem(name: "cameras", value: cameras.joined(separator: ",")))
        }
        if !labels.isEmpty {
            items.append(URLQueryItem(name: "labels", value: labels.joined(separator: ",")))
        }
        if let before {
            items.append(URLQueryItem(name: "before", value: "\(Int(before.timeIntervalSince1970))"))
        }
        if let after {
            items.append(URLQueryItem(name: "after", value: "\(Int(after.timeIntervalSince1970))"))
        }
        var components = URLComponents()
        components.path = "/api/events"
        components.queryItems = items
        let path = components.string ?? "/api/events"
        return try await http.get(path)
    }

    /// Fetches a single event by id from `/api/events/<id>`. Used by the
    /// notification deep-link, where the event may not be in the local cache.
    func event(id: String) async throws -> FrigateEvent {
        try await http.get("/api/events/\(id)")
    }

    /// Deletes an event (and its clip/snapshot) via `DELETE /api/events/<id>`.
    /// Used to prune a false positive from the review feed.
    func deleteEvent(id: String) async throws {
        try await http.delete("/api/events/\(id)")
    }

    /// Frigate Review feed (`GET /api/review`, 0.14+). Alerts + detections over a
    /// time window. `reviewed: false` → only unreviewed; nil → all.
    func review(cameras: [String] = [], severity: ReviewItem.Severity? = nil,
                reviewed: Bool? = nil, before: Date? = nil, after: Date? = nil,
                limit: Int = 100) async throws -> [ReviewItem] {
        var items: [URLQueryItem] = [URLQueryItem(name: "limit", value: "\(limit)")]
        if !cameras.isEmpty { items.append(.init(name: "cameras", value: cameras.joined(separator: ","))) }
        if let severity { items.append(.init(name: "severity", value: severity.rawValue)) }
        if let reviewed { items.append(.init(name: "reviewed", value: reviewed ? "1" : "0")) }
        if let before { items.append(.init(name: "before", value: "\(Int(before.timeIntervalSince1970))")) }
        if let after { items.append(.init(name: "after", value: "\(Int(after.timeIntervalSince1970))")) }
        var components = URLComponents()
        components.path = "/api/review"
        components.queryItems = items
        return try await http.get(components.string ?? "/api/review")
    }

    /// Mark review items reviewed/unreviewed (`POST /api/reviews/viewed`).
    func markReviewed(ids: [String], reviewed: Bool = true) async throws {
        struct Body: Encodable { let ids: [String]; let reviewed: Bool }
        try await http.post("/api/reviews/viewed", body: Body(ids: ids, reviewed: reviewed))
    }

    /// A representative thumbnail for a review item: the first underlying detection
    /// event's snapshot, falling back to the camera's latest frame.
    func reviewThumbnailURL(_ item: ReviewItem) -> URL {
        if let first = item.detectionIDs.first { return eventSnapshotURL(id: first) }
        return snapshotURL(camera: item.camera)
    }

    /// URL of an event's snapshot still.
    func eventSnapshotURL(id: String) -> URL {
        resolveFrigateURL("/api/events/\(id)/snapshot.jpg", against: http.baseURL)!
    }

    /// URL of an event's recorded clip.
    func eventClipURL(id: String) -> URL {
        resolveFrigateURL("/api/events/\(id)/clip.mp4", against: http.baseURL)!
    }

    // MARK: - Continuous recordings (Phase 6)

    /// Continuous-recording segments overlapping a camera/time range
    /// (`/api/<camera>/recordings?after&before`, epoch-seconds). Empty → no footage.
    /// Gaps between consecutive segments mean recording was off then.
    func recordings(camera: String, after: Date, before: Date) async throws -> [RecordingSegment] {
        let base = apiPath(["api", camera, "recordings"])
        let path = "\(base)?after=\(Int(after.timeIntervalSince1970))&before=\(Int(before.timeIntervalSince1970))"
        return try await http.get(path)
    }

    /// HLS playlist for scrubbable recorded playback of a camera/time range
    /// (`/vod/<camera>/start/<unix>/end/<unix>/index.m3u8`, served by Frigate's
    /// nginx-vod-module). HLS, not MP4 — AVPlayer streams + seeks it natively.
    func recordingVODURL(camera: String, start: Date, end: Date) -> URL {
        let path = apiPath([
            "vod", camera, "start", "\(Int(start.timeIntervalSince1970))",
            "end", "\(Int(end.timeIntervalSince1970))", "index.m3u8",
        ])
        return resolveFrigateURL(path, against: http.baseURL)!
    }

    /// MP4 export of an arbitrary recorded range
    /// (`/api/<camera>/start/<unix>/end/<unix>/clip.mp4`) — for save/share.
    func recordingClipURL(camera: String, start: Date, end: Date) -> URL {
        let path = apiPath([
            "api", camera, "start", "\(Int(start.timeIntervalSince1970))",
            "end", "\(Int(end.timeIntervalSince1970))", "clip.mp4",
        ])
        return resolveFrigateURL(path, against: http.baseURL)!
    }

    /// Low-res MOTION-PREVIEW MP4 of an arbitrary range
    /// (`/api/<camera>/start/<unix>/end/<unix>/preview.mp4`) — Frigate's small,
    /// keyframe-dense scrub-preview media (pre-generated hourly previews for
    /// finalized hours + cached frames for the current hour). Drives the quick
    /// motion preview shown while dragging the scrubber.
    func previewVODURL(camera: String, start: Date, end: Date) -> URL {
        let path = apiPath([
            "api", camera, "start", "\(Int(start.timeIntervalSince1970))",
            "end", "\(Int(end.timeIntervalSince1970))", "preview.mp4",
        ])
        return resolveFrigateURL(path, against: http.baseURL)!
    }

    private func apiPath(_ components: [String]) -> String {
        "/" + components.map(escapePathComponent).joined(separator: "/")
    }

    private func escapePathComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
