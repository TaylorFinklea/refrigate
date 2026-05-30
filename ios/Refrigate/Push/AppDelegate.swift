import UIKit
import UserNotifications

/// Bridges UIKit's APNs lifecycle and `UNUserNotificationCenter` callbacks
/// into the push package. Installed on `RefrigateApp` via
/// `@UIApplicationDelegateAdaptor`.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // FRIGATE_ALERT is reserved for the notification actions added in
        // Phase 2.1; registering it now keeps the payload's category valid.
        center.setNotificationCategories([
            UNNotificationCategory(identifier: "FRIGATE_ALERT", actions: [], intentIdentifiers: [])
        ])
        // Cold launches that opened the app from a notification tap deliver
        // the payload here in addition to (sometimes ahead of) the
        // didReceive: delegate callback. Surface it to the router either way.
        if let remote = launchOptions?[.remoteNotification] as? [AnyHashable: Any] {
            NotificationRouter.shared.handleNotification(userInfo: remote)
        }
        Task { await PushManager.shared.syncIfEnabled() }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        PushManager.shared.handleDeviceToken(deviceToken)
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        PushManager.shared.handleRegistrationFailure(error)
    }
}

extension AppDelegate: @preconcurrency UNUserNotificationCenterDelegate {
    /// A push arrived while the app is in the foreground. Still present it as
    /// a banner — security alerts shouldn't be silently swallowed just because
    /// the app happens to be open, possibly on an unrelated screen.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    /// The user tapped a notification — hand its payload to the router so
    /// `RootView` can open the matching Event Detail screen.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        NotificationRouter.shared.handleNotification(
            userInfo: response.notification.request.content.userInfo
        )
        completionHandler()
    }
}
