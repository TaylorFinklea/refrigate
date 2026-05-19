import Foundation
@testable import Refrigate

final class MockHTTPSession: HTTPSession, @unchecked Sendable {
    typealias Responder = @Sendable (URLRequest) throws -> (Data, HTTPURLResponse)

    private let responder: Responder
    private(set) var requests: [URLRequest] = []
    private let lock = NSLock()

    init(responder: @escaping Responder) {
        self.responder = responder
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lock.lock()
        requests.append(request)
        lock.unlock()
        let (data, response) = try responder(request)
        return (data, response)
    }

    static func ok(json: String) -> MockHTTPSession {
        MockHTTPSession { request in
            let data = json.data(using: .utf8) ?? Data()
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/2",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (data, response)
        }
    }

    static func status(_ code: Int, body: String = "") -> MockHTTPSession {
        MockHTTPSession { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: code,
                httpVersion: "HTTP/2",
                headerFields: nil
            )!
            return (body.data(using: .utf8) ?? Data(), response)
        }
    }
}
