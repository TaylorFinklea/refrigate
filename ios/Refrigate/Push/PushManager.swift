import Foundation
import Observation
import UIKit
import UserNotifications

/// Orchestrates push notifications app-side: requests authorization, asks the
/// system for an APNs token, and registers/deregisters that token with the
/// notifier. The `AppDelegate` feeds it the OS-level callbacks; `SettingsScreen`
/// drives `enableNotifications()` / `deregister()` and reads `status`.
@Observable
@MainActor
final class PushManager {
    static let shared = PushManager()

    /// Where registration currently stands, surfaced in Settings.
    enum Status: Equatable {
        case disabled
        case requesting
        case registered
        case denied
        case failed(String)
    }

    private(set) var status: Status = .disabled
    private(set) var deviceToken: String?

    /// The most recent fire-and-forget registration `Task`, exposed so tests can
    /// `await registrationTask?.value` instead of racing the detached work.
    /// Production code never reads it.
    @ObservationIgnored private(set) var registrationTask: Task<Void, Never>?

    @ObservationIgnored private let settings: PushSettingsStore
    @ObservationIgnored private let client: DeviceRegistering
    @ObservationIgnored private let authority: NotificationAuthorityProviding
    @ObservationIgnored private let registrar: RemoteNotificationRegistrar

    init(
        settings: PushSettingsStore = NotifierSettings.shared,
        client: DeviceRegistering = PushRegistrationClient(),
        authority: NotificationAuthorityProviding = SystemNotificationAuthority(),
        registrar: RemoteNotificationRegistrar = SystemRemoteNotificationRegistrar()
    ) {
        self.settings = settings
        self.client = client
        self.authority = authority
        self.registrar = registrar
    }

    /// The user turned the Notifications toggle on. Requests authorization
    /// first; only persists `notificationsEnabled = true` if it's granted, so
    /// the toggle never sits in a misleading on-but-denied state.
    func enableNotifications() async {
        let granted = await requestAuthorization()
        guard granted else {
            settings.notificationsEnabled = false
            settings.persist()
            status = .denied
            return
        }
        settings.notificationsEnabled = true
        settings.persist()
        status = .requesting
        registrar.registerForRemoteNotifications()
    }

    /// Called on launch. Re-registers when the user has notifications on —
    /// APNs tokens can rotate between launches. If iOS no longer reports
    /// authorization, the persisted enabled flag is corrected so the UI
    /// matches reality.
    func syncIfEnabled() async {
        guard settings.notificationsEnabled else {
            status = .disabled
            return
        }
        let authorizationStatus = await authority.currentAuthorizationStatus()
        let authorized: Bool
        switch authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            authorized = true
        default:
            authorized = false
        }
        guard authorized else {
            settings.notificationsEnabled = false
            settings.persist()
            status = .denied
            return
        }
        status = .requesting
        registrar.registerForRemoteNotifications()
    }

    /// APNs handed us a device token (via `AppDelegate`). Hex-encode it and
    /// register with the notifier.
    func handleDeviceToken(_ tokenData: Data) {
        let token = tokenData.map { String(format: "%02x", $0) }.joined()
        deviceToken = token
        registrationTask = Task { await register(token: token) }
    }

    /// APNs registration failed at the OS level (e.g. no network, or the
    /// device has no push capability).
    func handleRegistrationFailure(_ error: Error) {
        status = .failed(error.localizedDescription)
    }

    /// Turn notifications off and tell the notifier to stop pushing here.
    /// Used by the Settings toggle and by sign-out. Surfaces transport
    /// failures so the user can retry instead of silently leaving the
    /// notifier sending pushes to a device that's "off".
    func deregister() async {
        settings.notificationsEnabled = false
        settings.persist()
        guard let token = deviceToken, let url = settings.notifierURL else {
            status = .disabled
            return
        }
        do {
            try await client.deregister(token: token, notifierURL: url, secret: settings.registrationSecret)
            status = .disabled
        } catch PushRegistrationError.unauthorized {
            status = .failed("The notifier rejected the registration secret.")
        } catch PushRegistrationError.server(let status) {
            self.status = .failed("Notifier returned HTTP \(status).")
        } catch {
            status = .failed("Couldn't tell the notifier to stop. Try again.")
        }
    }

    /// Re-try registration with the notifier when something the user just
    /// edited (URL, secret) might have unblocked a previously failed attempt.
    /// SettingsScreen calls this after persisting field changes.
    func retryIfPending() {
        guard settings.notificationsEnabled,
              let token = deviceToken,
              settings.notifierURL != nil,
              !settings.registrationSecret.isEmpty else {
            return
        }
        if case .registered = status { return }
        registrationTask = Task { await register(token: token) }
    }

    /// Opens the system Settings app on this app's notification preferences,
    /// so a user whose status is `.denied` can re-enable permission.
    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func requestAuthorization() async -> Bool {
        do {
            return try await authority.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            status = .failed(error.localizedDescription)
            return false
        }
    }

    private func register(token: String) async {
        guard settings.notificationsEnabled else { return }
        // No secret configured yet — the notifier would reject the request, so
        // don't POST and don't flip `status` to a misleading value. Settings
        // retry will re-drive registration once a secret is entered.
        guard !settings.registrationSecret.isEmpty else { return }
        guard let url = settings.notifierURL else {
            status = .failed("Set the notifier URL in Settings.")
            return
        }
        do {
            try await client.register(
                token: token,
                environment: PushEnvironment.current,
                notifierURL: url,
                secret: settings.registrationSecret
            )
            status = .registered
        } catch PushRegistrationError.unauthorized {
            status = .failed("The notifier rejected the registration secret.")
        } catch PushRegistrationError.server(let status) {
            self.status = .failed("Notifier returned HTTP \(status).")
        } catch {
            status = .failed("Couldn't reach the notifier.")
        }
    }
}

// MARK: - Injectable seams

/// The slice of `NotifierSettings` that `PushManager` reads and writes. A
/// protocol seam so tests can drive registration logic without the App Group /
/// Keychain storage that `NotifierSettings` hard-wires in its initializer.
@MainActor
protocol PushSettingsStore: AnyObject {
    var notificationsEnabled: Bool { get set }
    var registrationSecret: String { get }
    var notifierURL: URL? { get }
    func persist()
}

extension NotifierSettings: PushSettingsStore {}

/// The device-registration calls `PushManager` makes against the notifier.
/// `PushRegistrationClient` conforms; tests substitute a stub.
protocol DeviceRegistering: Sendable {
    func register(token: String, environment: String, notifierURL: URL, secret: String) async throws
    func deregister(token: String, notifierURL: URL, secret: String) async throws
}

/// Requests notification authorization and reports the current authorization
/// status. Wraps `UNUserNotificationCenter.current()` in production.
@MainActor
protocol NotificationAuthorityProviding {
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func currentAuthorizationStatus() async -> UNAuthorizationStatus
}

/// Asks the OS to begin APNs registration. Wraps `UIApplication.shared` in
/// production.
@MainActor
protocol RemoteNotificationRegistrar {
    func registerForRemoteNotifications()
}

/// Production `NotificationAuthorityProviding` over `UNUserNotificationCenter`.
@MainActor
struct SystemNotificationAuthority: NotificationAuthorityProviding {
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        try await UNUserNotificationCenter.current().requestAuthorization(options: options)
    }

    func currentAuthorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

/// Production `RemoteNotificationRegistrar` over `UIApplication.shared`.
@MainActor
struct SystemRemoteNotificationRegistrar: RemoteNotificationRegistrar {
    func registerForRemoteNotifications() {
        UIApplication.shared.registerForRemoteNotifications()
    }
}
