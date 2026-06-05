import Foundation
import Observation

@Observable
@MainActor
final class CredentialEditorViewModel {
    var username: String = ""
    var password: String = ""
    var isSaving = false
    var errorMessage: String?

    private let profile: ServerProfile
    private let session: HTTPSession
    private let keychain: KeychainStore

    init(profile: ServerProfile, session: HTTPSession, keychain: KeychainStore) {
        self.profile = profile
        self.session = session
        self.keychain = keychain
        self.username = Self.storedUsername(
            for: FrigateAuthMode(rawValue: profile.authMode),
            credential: try? keychain.load(for: profile.id)
        )
    }

    var canSave: Bool {
        !isSaving &&
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !password.isEmpty
    }

    func save() async -> Bool {
        errorMessage = nil
        guard canSave else {
            errorMessage = "Enter a username and password."
            return false
        }
        guard let mode = FrigateAuthMode(rawValue: profile.authMode), mode != .none else {
            errorMessage = "This server doesn't use saved credentials."
            return false
        }

        isSaving = true
        defer { isSaving = false }

        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch mode {
            case .basic:
                var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
                http.authorization = .basic(username: username, password: password)
                _ = try await FrigateClient(http: http).config()
                try keychain.save(.basic(username: username, password: password), for: profile.id)
            case .jwt:
                let http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
                try await FrigateClient(http: http).login(username: username, password: password)
                try keychain.save(.frigateLogin(username: username, password: password), for: profile.id)
            case .none:
                break
            }
            return true
        } catch {
            errorMessage = friendlyMessage(for: error)
            return false
        }
    }

    private func friendlyMessage(for error: Error) -> String {
        if let frigate = error as? FrigateError {
            switch frigate {
            case .invalidURL: return "Invalid server URL."
            case .transport: return "Couldn't reach the server. Check the URL and your network."
            case .http(let status, _): return "Server returned HTTP \(status)."
            case .unauthorized: return "Credentials were rejected."
            case .notFound: return "Server didn't recognize the request."
            case .decoding: return "Got an unexpected response from the server."
            }
        }
        return "Something went wrong: \(error.localizedDescription)"
    }

    private static func storedUsername(
        for mode: FrigateAuthMode?,
        credential: KeychainStore.StoredCredential?
    ) -> String {
        switch (mode, credential) {
        case (.basic, .basic(let username, _)),
             (.jwt, .frigateLogin(let username, _)):
            return username
        default:
            return ""
        }
    }
}
