import Testing
import Foundation
@testable import Refrigate

@MainActor
@Suite struct CredentialEditorViewModelTests {

    @Test func basicAuthUpdateVerifiesBeforeSaving() async throws {
        let profile = profile(authMode: "basic")
        let keychain = KeychainStore(service: "test.\(UUID().uuidString)")
        let expectedHeader = "Basic \(Data("new-admin:better-secret".utf8).base64EncodedString())"
        let session = MockHTTPSession { request in
            #expect(request.url?.path == "/api/config")
            #expect(request.value(forHTTPHeaderField: "Authorization") == expectedHeader)
            let body = #"{"version":"0.14.0","cameras":{},"auth":{"enabled":false}}"#
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/2",
                headerFields: nil
            )!
            return (Data(body.utf8), response)
        }
        let viewModel = CredentialEditorViewModel(profile: profile, session: session, keychain: keychain)

        viewModel.username = "new-admin"
        viewModel.password = "better-secret"
        let didSave = await viewModel.save()

        #expect(didSave)
        #expect(viewModel.errorMessage == nil)
        #expect(try keychain.load(for: profile.id) == .basic(username: "new-admin", password: "better-secret"))
    }

    @Test func frigateLoginUpdateLogsInBeforeSaving() async throws {
        let profile = profile(authMode: "jwt")
        let keychain = KeychainStore(service: "test.\(UUID().uuidString)")
        let session = MockHTTPSession { request in
            #expect(request.url?.path == "/api/login")
            #expect(request.httpMethod == "POST")
            let body = try #require(request.httpBody)
            let login = try JSONDecoder().decode(LoginBody.self, from: body)
            #expect(login.user == "taylor")
            #expect(login.password == "better-secret")
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/2",
                headerFields: ["Set-Cookie": "frigate_token=jwt-xyz; HttpOnly"]
            )!
            return (Data("{}".utf8), response)
        }
        let viewModel = CredentialEditorViewModel(profile: profile, session: session, keychain: keychain)

        viewModel.username = "taylor"
        viewModel.password = "better-secret"
        let didSave = await viewModel.save()

        #expect(didSave)
        #expect(viewModel.errorMessage == nil)
        #expect(try keychain.load(for: profile.id) == .frigateLogin(username: "taylor", password: "better-secret"))
    }

    @Test func rejectedCredentialsDoNotOverwriteExistingCredential() async throws {
        let profile = profile(authMode: "basic")
        let keychain = KeychainStore(service: "test.\(UUID().uuidString)")
        try keychain.save(.basic(username: "old", password: "still-valid"), for: profile.id)
        let session = MockHTTPSession.status(401)
        let viewModel = CredentialEditorViewModel(profile: profile, session: session, keychain: keychain)

        viewModel.username = "wrong"
        viewModel.password = "bad"
        let didSave = await viewModel.save()

        #expect(!didSave)
        #expect(viewModel.errorMessage == "Credentials were rejected.")
        #expect(try keychain.load(for: profile.id) == .basic(username: "old", password: "still-valid"))
    }

    @Test func preloadsExistingUsernameWithoutPassword() throws {
        let profile = profile(authMode: "jwt")
        let keychain = KeychainStore(service: "test.\(UUID().uuidString)")
        try keychain.save(.frigateLogin(username: "stored-user", password: "stored-password"), for: profile.id)

        let viewModel = CredentialEditorViewModel(
            profile: profile,
            session: MockHTTPSession.ok(json: "{}"),
            keychain: keychain
        )

        #expect(viewModel.username == "stored-user")
        #expect(viewModel.password.isEmpty)
    }

    private func profile(authMode: String) -> ServerProfile {
        ServerProfile(
            serverURL: URL(string: "https://frigate.lan")!,
            displayName: "frigate.lan",
            authMode: authMode
        )
    }
}

private struct LoginBody: Decodable {
    let user: String
    let password: String
}
