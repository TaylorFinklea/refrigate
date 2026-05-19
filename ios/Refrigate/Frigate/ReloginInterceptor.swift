import Foundation

/// Wraps any FrigateClient call so that a single `.unauthorized` failure
/// triggers a re-login (only for `.frigateLogin` credentials) and one retry.
@MainActor
final class ReloginInterceptor {
    typealias CredentialProvider = @MainActor () -> KeychainStore.StoredCredential?

    private let http: FrigateHTTPClient
    private let credential: CredentialProvider

    init(http: FrigateHTTPClient, credential: @escaping CredentialProvider) {
        self.http = http
        self.credential = credential
    }

    func execute<T>(_ operation: @MainActor (FrigateClient) async throws -> T) async throws -> T {
        let client = FrigateClient(http: http)
        do {
            return try await operation(client)
        } catch FrigateError.unauthorized {
            guard case .frigateLogin(let user, let pass) = credential() else {
                throw FrigateError.unauthorized
            }
            try await client.login(username: user, password: pass)
            return try await operation(client)
        }
    }
}
