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

    /// The user turned the Notifications toggle on. Persist the choice, then
    /// request authorization and an APNs token.
    func enableNotifications() async {
        settings.notificationsEnabled = true
        settings.persist()
        await requestAndRegister()
    }

    /// Called on launch. Re-registers when the user has notifications on —
    /// APNs tokens can rotate between launches, and `requestAuthorization`
    /// returns the existing decision without re-prompting.
    func syncIfEnabled() async {
        guard settings.notificationsEnabled else {
            status = .disabled
            return
        }
        await requestAndRegister()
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
    /// Used by the Settings toggle and by sign-out.
    func deregister() async {
        settings.notificationsEnabled = false
        settings.persist()
        status = .disabled
        guard let token = deviceToken, let url = settings.notifierURL else { return }
        try? await client.deregister(token: token, notifierURL: url, secret: settings.registrationSecret)
    }

    private func requestAndRegister() async {
        let center = UNUserNotificationCenter.current()
        let granted: Bool
        do {
            granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            status = .failed(error.localizedDescription)
            return
        }
        guard granted else {
            status = .denied
            return
        }
        status = .requesting
        UIApplication.shared.registerForRemoteNotifications()
    }

    private func register(token: String) async {
        guard settings.notificationsEnabled else { return }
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
        } catch {
            status = .failed("Couldn't reach the notifier.")
        }
    }
}
