import Foundation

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

    func get<T: Decodable>(_ path: String) async throws -> T {
        let data = try await performRaw(method: "GET", path: path)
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
        guard let url = URL(string: path, relativeTo: baseURL) else {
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
