import Foundation

/// Resolves a leading-slash app path against `base`, **preserving any base path**
/// so a Frigate reverse-proxied on a subpath (`https://host/frigate`) keeps its
/// prefix instead of resolving to the server root (which made subpath
/// deployments fail to connect entirely). Callers already percent-encode their
/// paths, so `percentEncodedPath`/`Query` are set without re-encoding; `path`
/// may carry a `?query`. For a non-subpath base the output is byte-identical to
/// the old `URL(string:relativeTo:)`.
func resolveFrigateURL(_ path: String, against base: URL) -> URL? {
    guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
        return nil
    }
    let rawPath: String
    let rawQuery: String?
    if let q = path.firstIndex(of: "?") {
        rawPath = String(path[..<q])
        rawQuery = String(path[path.index(after: q)...])
    } else {
        rawPath = path
        rawQuery = nil
    }
    var basePath = components.percentEncodedPath
    if basePath.hasSuffix("/") { basePath.removeLast() }
    let leaf = rawPath.hasPrefix("/") ? rawPath : "/" + rawPath
    components.percentEncodedPath = basePath + leaf
    components.percentEncodedQuery = rawQuery
    return components.url
}

struct FrigateHTTPClient: Sendable {
    enum Authorization: Sendable, Equatable {
        case none
        case bearer(String)
        case basic(username: String, password: String)

        fileprivate var headerValue: String? {
            switch self {
            case .none:
                return nil
            case .bearer(let token):
                return "Bearer \(token)"
            case .basic(let user, let pass):
                let credential = "\(user):\(pass)"
                guard let data = credential.data(using: .utf8) else { return nil }
                return "Basic \(data.base64EncodedString())"
            }
        }
    }

    let baseURL: URL
    let session: HTTPSession
    var authorization: Authorization = .none
    var defaultTimeout: TimeInterval = 10

    /// The Authorization header value the API sends (bearer/basic), exposed so the
    /// recorded-HLS player can sign its own /vod requests identically. nil for
    /// `.none` (Frigate-login / cookie auth, which rides on the cookie instead).
    var authorizationHeader: String? { authorization.headerValue }

    func get<T: Decodable>(_ path: String, timeout: TimeInterval? = nil) async throws -> T {
        let data = try await performRaw(method: "GET", path: path, timeout: timeout)
        return try decode(data)
    }

    func getData(_ path: String, accept: String? = nil, timeout: TimeInterval? = nil) async throws -> Data {
        try await performRaw(method: "GET", path: path, accept: accept, timeout: timeout)
    }

    func post<T: Decodable, Body: Encodable>(_ path: String, body: Body) async throws -> T {
        let data = try await performRaw(method: "POST", path: path, body: body)
        return try decode(data)
    }

    func post<Body: Encodable>(_ path: String, body: Body) async throws {
        _ = try await performRaw(method: "POST", path: path, body: body)
    }

    func delete(_ path: String) async throws {
        _ = try await performRaw(method: "DELETE", path: path)
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw FrigateError.decoding(String(describing: error))
        }
    }

    private func performRaw(
        method: String,
        path: String,
        body: Encodable? = nil,
        accept: String? = "application/json",
        timeout: TimeInterval? = nil
    ) async throws -> Data {
        guard let url = resolveFrigateURL(path, against: baseURL) else {
            throw FrigateError.invalidURL
        }

        var request = URLRequest(url: url, timeoutInterval: timeout ?? defaultTimeout)
        request.httpMethod = method
        if let accept {
            request.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if let header = authorization.headerValue {
            request.setValue(header, forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(AnyEncodable(body))
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw FrigateError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw FrigateError.http(status: -1, body: nil)
        }

        switch http.statusCode {
        case 200..<300:
            return data
        case 401, 403:
            throw FrigateError.unauthorized
        case 404:
            throw FrigateError.notFound
        default:
            throw FrigateError.http(status: http.statusCode, body: String(data: data, encoding: .utf8))
        }
    }
}

private struct AnyEncodable: Encodable {
    private let _encode: (Encoder) throws -> Void
    init(_ wrapped: Encodable) {
        self._encode = wrapped.encode
    }
    func encode(to encoder: Encoder) throws {
        try _encode(encoder)
    }
}
