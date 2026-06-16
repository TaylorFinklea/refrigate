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

    /// URL of an event's snapshot still.
    func eventSnapshotURL(id: String) -> URL {
        URL(string: "/api/events/\(id)/snapshot.jpg", relativeTo: http.baseURL)!
    }

    /// URL of an event's recorded clip.
    func eventClipURL(id: String) -> URL {
        URL(string: "/api/events/\(id)/clip.mp4", relativeTo: http.baseURL)!
    }

    /// URL of Frigate's stitched preview for a camera/time range.
    func cameraPreviewURL(
        camera: String,
        start: Date,
        end: Date,
        format: TimelinePreviewFormat
    ) -> URL {
        URL(string: cameraPreviewPath(camera: camera, start: start, end: end, format: format), relativeTo: http.baseURL)!
    }

    /// Downloads the stitched preview media through the authenticated HTTP client.
    func cameraPreviewData(
        camera: String,
        start: Date,
        end: Date,
        format: TimelinePreviewFormat
    ) async throws -> Data {
        try await http.getData(
            cameraPreviewPath(camera: camera, start: start, end: end, format: format),
            accept: format.acceptHeader,
            timeout: 30
        )
    }

    /// Fetches Frigate's low-framerate preview clips that overlap a camera/time range.
    func previewClips(camera: String, start: Date, end: Date) async throws -> [TimelinePreviewClip] {
        try await http.get(previewClipsPath(camera: camera, start: start, end: end))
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
        return URL(string: path, relativeTo: http.baseURL)!
    }

    /// MP4 export of an arbitrary recorded range
    /// (`/api/<camera>/start/<unix>/end/<unix>/clip.mp4`) — for save/share.
    func recordingClipURL(camera: String, start: Date, end: Date) -> URL {
        let path = apiPath([
            "api", camera, "start", "\(Int(start.timeIntervalSince1970))",
            "end", "\(Int(end.timeIntervalSince1970))", "clip.mp4",
        ])
        return URL(string: path, relativeTo: http.baseURL)!
    }

    private func cameraPreviewPath(
        camera: String,
        start: Date,
        end: Date,
        format: TimelinePreviewFormat
    ) -> String {
        apiPath([
            "api",
            camera,
            "start",
            apiTimestamp(start),
            "end",
            apiTimestamp(end),
            "preview.\(format.pathExtension)"
        ])
    }

    private func previewClipsPath(camera: String, start: Date, end: Date) -> String {
        apiPath([
            "api",
            "preview",
            camera,
            "start",
            apiTimestamp(start),
            "end",
            apiTimestamp(end)
        ])
    }

    private func apiPath(_ components: [String]) -> String {
        "/" + components.map(escapePathComponent).joined(separator: "/")
    }

    private func escapePathComponent(_ value: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func apiTimestamp(_ date: Date) -> String {
        let value = date.timeIntervalSince1970
        let formatted = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), value)
        return formatted
            .replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\.$"#, with: "", options: .regularExpression)
    }
}
