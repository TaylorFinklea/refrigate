import Foundation
@preconcurrency import KeychainAccess

struct KeychainStore: @unchecked Sendable {
    enum StoredCredential: Equatable, Sendable {
        case bearer(String)
        case basic(username: String, password: String)
        /// Frigate's JWT login flow: the server returns a session cookie. We persist the
        /// user/password so we can re-establish the cookie if it expires.
        case frigateLogin(username: String, password: String)
    }

    private let keychain: Keychain

    init(service: String = "dev.finklea.refrigate.credentials") {
        // .whenUnlockedThisDeviceOnly keeps server credentials out of iCloud
        // Keychain and encrypted backups so they never migrate off this device.
        // Safe for "ThisDeviceOnly": only the foreground app reads these; the
        // Notification Service Extension is nonce-gated and never touches the
        // Keychain, so a locked-device push has no reader to fail.
        self.keychain = Keychain(service: service)
            .accessibility(.whenUnlockedThisDeviceOnly)
    }

    func save(_ credential: StoredCredential, for serverID: String) throws {
        let encoded = try JSONEncoder().encode(credential.persisted)
        try keychain.set(encoded, key: serverID)
    }

    func load(for serverID: String) throws -> StoredCredential? {
        guard let data = try keychain.getData(serverID) else { return nil }
        let persisted = try JSONDecoder().decode(PersistedCredential.self, from: data)
        return persisted.credential
    }

    func clear(for serverID: String) throws {
        try keychain.remove(serverID)
    }
}

private struct PersistedCredential: Codable {
    let kind: String
    let token: String?
    let username: String?
    let password: String?

    var credential: KeychainStore.StoredCredential? {
        switch kind {
        case "bearer":
            return token.map(KeychainStore.StoredCredential.bearer)
        case "basic":
            guard let username, let password else { return nil }
            return .basic(username: username, password: password)
        case "frigateLogin":
            guard let username, let password else { return nil }
            return .frigateLogin(username: username, password: password)
        default:
            return nil
        }
    }
}

private extension KeychainStore.StoredCredential {
    var persisted: PersistedCredential {
        switch self {
        case .bearer(let token):
            return PersistedCredential(kind: "bearer", token: token, username: nil, password: nil)
        case .basic(let username, let password):
            return PersistedCredential(kind: "basic", token: nil, username: username, password: password)
        case .frigateLogin(let username, let password):
            return PersistedCredential(kind: "frigateLogin", token: nil, username: username, password: password)
        }
    }
}
