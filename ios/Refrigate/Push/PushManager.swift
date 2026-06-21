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

    @ObservationIgnored private let settings: NotifierSettings
    @ObservationIgnored private let client: PushRegistrationClient

    init(settings: NotifierSettings = .shared, client: PushRegistrationClient = PushRegistrationClient()) {
        self.settings = settings
        self.client = client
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
        UIApplication.shared.registerForRemoteNotifications()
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
        let center = UNUserNotificationCenter.current()
        let current = await center.notificationSettings()
        let authorized: Bool
        switch current.authorizationStatus {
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
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// APNs handed us a device token (via `AppDelegate`). Hex-encode it and
    /// register with the notifier.
    func handleDeviceToken(_ tokenData: Data) {
        let token = tokenData.map { String(format: "%02x", $0) }.joined()
        deviceToken = token
        Task { await register(token: token) }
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
        Task { await register(token: token) }
    }

    /// Opens the system Settings app on this app's notification preferences,
    /// so a user whose status is `.denied` can re-enable permission.
    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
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
