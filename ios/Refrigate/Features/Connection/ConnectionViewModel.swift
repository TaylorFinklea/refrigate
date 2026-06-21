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
        guard !isWorking else { return }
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
        guard !isWorking else { return }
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
        // Pick a default scheme by host shape when the user types no scheme.
        // LAN-shaped hosts (IPv4 literals, *.local, unqualified single-label
        // names) serve plaintext http and are exempt from ATS, so default them
        // to http; a dotted public hostname is ATS-enforced and defaults to
        // https. An explicitly typed scheme always wins.
        let withScheme: String
        if trimmed.contains("://") {
            withScheme = trimmed
        } else {
            withScheme = (Self.isLocalNetworkHost(trimmed) ? "http://" : "https://") + trimmed
        }
        guard let url = URL(string: withScheme), url.host != nil else { return nil }
        return url
    }

    /// Whether a bare host (no scheme), optionally with a `:port` or path,
    /// addresses a local-network server that typically serves plaintext http:
    /// an IPv4 literal, a `*.local` mDNS name, or an unqualified single-label
    /// hostname. iOS exempts these from App Transport Security (IP literals
    /// always; `.local` + unqualified names via `NSAllowsLocalNetworking`), so
    /// they default to http. Everything else (a dotted public hostname) is
    /// ATS-enforced and defaults to https.
    nonisolated static func isLocalNetworkHost(_ input: String) -> Bool {
        let hostPort = input.split(separator: "/", maxSplits: 1).first.map(String.init) ?? input
        let host = hostPort.split(separator: ":", maxSplits: 1).first.map(String.init) ?? hostPort
        guard !host.isEmpty else { return false }
        if host.lowercased().hasSuffix(".local") { return true }
        if isIPv4Literal(host) { return true }
        return !host.contains(".")  // unqualified single-label hostname
    }

    private nonisolated static func isIPv4Literal(_ host: String) -> Bool {
        let octets = host.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4 else { return false }
        return octets.allSatisfy { octet in
            guard let value = Int(octet), (0...255).contains(value), String(value) == octet else { return false }
            return true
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
}
