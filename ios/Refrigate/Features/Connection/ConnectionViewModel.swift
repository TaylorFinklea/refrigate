import Foundation
import Observation

@Observable
@MainActor
final class ConnectionViewModel {
    enum Step: Equatable {
        case url
        case credentials(FrigateAuthMode)
        case done
    }

    var serverURLText: String = ""
    var username: String = ""
    var password: String = ""
    var step: Step = .url
    var isWorking: Bool = false
    var errorMessage: String?

    private let session: HTTPSession
    private let profileStore: ServerProfileStore
    private let keychain: KeychainStore

    init(session: HTTPSession, profileStore: ServerProfileStore, keychain: KeychainStore) {
        self.session = session
        self.profileStore = profileStore
        self.keychain = keychain
    }

    /// Drop back to the URL step while preserving every field the user has
    /// typed. The credentials step is reached after `probe()` discovers
    /// auth, so if Frigate's auth detection was right but the URL is wrong
    /// (typo, wrong port, wrong subdomain) the user otherwise has no way
    /// to fix it without starting over.
    func backToURLStep() {
        errorMessage = nil
        step = .url
    }

    func probe() async {
        errorMessage = nil
        guard let url = normalizedURL(from: serverURLText) else {
            errorMessage = "Enter a server URL like https://frigate.local:5000"
            return
        }
        isWorking = true
        defer { isWorking = false }

        do {
            let mode = try await FrigateAuth(session: session).detect(serverURL: url)
            switch mode {
            case .none:
                profileStore.setActive(ServerProfile(serverURL: url, displayName: url.host ?? "Frigate", authMode: mode.rawValue))
                step = .done
            case .basic, .jwt:
                step = .credentials(mode)
            }
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    func submitCredentials() async {
        errorMessage = nil
        guard case .credentials(let mode) = step,
              let url = normalizedURL(from: serverURLText) else {
            return
        }
        isWorking = true
        defer { isWorking = false }

        do {
            let id = url.absoluteString
            switch mode {
            case .basic:
                var probe = FrigateHTTPClient(baseURL: url, session: session)
                probe.authorization = .basic(username: username, password: password)
                _ = try await FrigateClient(http: probe).config()
                try keychain.save(.basic(username: username, password: password), for: id)
            case .jwt:
                let login = FrigateHTTPClient(baseURL: url, session: session)
                try await FrigateClient(http: login).login(username: username, password: password)
                try keychain.save(.frigateLogin(username: username, password: password), for: id)
            case .none:
                break
            }
            profileStore.setActive(ServerProfile(serverURL: url, displayName: url.host ?? "Frigate", authMode: mode.rawValue))
            step = .done
        } catch {
            errorMessage = friendlyMessage(for: error)
        }
    }

    private func normalizedURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let withScheme = trimmed.contains("://") ? trimmed : "http://\(trimmed)"
        guard let url = URL(string: withScheme), url.host != nil else { return nil }
        return url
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
}
