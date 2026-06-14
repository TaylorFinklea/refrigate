import Foundation
import Observation
@preconcurrency import KeychainAccess

/// Persisted configuration for the Plan 2A notifier service: where it lives
/// and the secret that gates device registration.
///
/// The URL and enabled flag live in the App Group `UserDefaults` suite so the
/// Notification Service Extension could read them; the registration secret
/// lives in the Keychain. Edits are kept in memory for SwiftUI binding and
/// flushed to storage with `persist()`.
@Observable
@MainActor
final class NotifierSettings {
    static let shared = NotifierSettings()

    static let appGroup = "group.dev.finklea.refrigate"

    var notifierURLString: String
    var registrationSecret: String
    var notificationsEnabled: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let keychain: Keychain

    private enum Keys {
        static let url = "notifierURL"
        static let secret = "registrationSecret"
        static let enabled = "notificationsEnabled"
    }

    init() {
        let defaults = UserDefaults(suiteName: Self.appGroup) ?? .standard
        // ThisDeviceOnly: the registration secret stays out of iCloud Keychain
        // and backups so it never migrates to another device.
        let keychain = Keychain(service: "dev.finklea.refrigate.notifier")
            .accessibility(.whenUnlockedThisDeviceOnly)
        self.defaults = defaults
        self.keychain = keychain
        self.notifierURLString = defaults.string(forKey: Keys.url) ?? ""
        self.notificationsEnabled = defaults.bool(forKey: Keys.enabled)
        self.registrationSecret = (try? keychain.get(Keys.secret)) ?? ""
    }

    /// Flushes the current values to the App Group defaults and the Keychain.
    func persist() {
        defaults.set(notifierURLString, forKey: Keys.url)
        defaults.set(notificationsEnabled, forKey: Keys.enabled)
        try? keychain.set(registrationSecret, key: Keys.secret)
    }

    /// The notifier base URL, or nil when it's unset or unparseable.
    var notifierURL: URL? {
        let trimmed = notifierURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme != nil else {
            return nil
        }
        return url
    }
}
