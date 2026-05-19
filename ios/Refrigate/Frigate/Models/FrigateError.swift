import Foundation

enum FrigateError: Error, Equatable {
    case invalidURL
    case transport(URLError)
    case http(status: Int, body: String?)
    case unauthorized
    case notFound
    case decoding(String)

    var isAuthFailure: Bool {
        self == .unauthorized
    }
}
