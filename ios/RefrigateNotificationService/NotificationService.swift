import UserNotifications

/// Notification Service Extension. When the notifier sends a push with
/// `mutable-content: 1`, iOS hands the payload here before display so we can
/// download the alert snapshot from `refrigate.imageURL` and attach it as the
/// notification's media. Any failure — no image URL, a download error, or the
/// ~30s budget expiring — falls back to the text-only notification.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttemptContent: UNMutableNotificationContent?
    private var downloadTask: URLSessionDownloadTask?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        bestAttemptContent = request.content.mutableCopy() as? UNMutableNotificationContent

        guard let bestAttemptContent,
              let imageURL = Self.imageURL(from: request.content.userInfo) else {
            deliver()
            return
        }

        // Bounded session so a stalled snapshot fetch doesn't burn the NSE's
        // ~30s budget. Both timeouts are well under the OS limit.
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration: config)
        downloadTask = session.downloadTask(with: imageURL) { [weak self] location, _, _ in
            if let location, let attachment = Self.attachment(downloadedTo: location) {
                bestAttemptContent.attachments = [attachment]
            }
            self?.deliver()
        }
        downloadTask?.resume()
    }

    /// Called when the extension's time budget is nearly up — cancel any
    /// in-flight download, deliver whatever we have (image or not) rather
    /// than letting the OS drop the push.
    override func serviceExtensionTimeWillExpire() {
        downloadTask?.cancel()
        deliver()
    }

    /// Hands the best-effort content to the system, nilling the handler so
    /// a late completion (e.g. download finishing after expiration kicked in)
    /// doesn't double-deliver.
    private func deliver() {
        guard let handler = contentHandler, let content = bestAttemptContent else { return }
        contentHandler = nil
        handler(content)
    }

    /// Pulls `refrigate.imageURL` out of the APNs payload and validates it.
    /// The URL is server-controlled, so only http/https with a non-empty host is
    /// accepted — `file://`, `data://` and other schemes (the SSRF-style vectors)
    /// are dropped and the caller falls back to a text-only notification. http
    /// stays allowed because the app supports LAN notifiers over http (ATS
    /// `NSAllowsLocalNetworking`); ATS still blocks non-local cleartext loads.
    private static func imageURL(from userInfo: [AnyHashable: Any]) -> URL? {
        guard let refrigate = userInfo["refrigate"] as? [String: Any],
              let string = refrigate["imageURL"] as? String,
              let url = URL(string: string),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    /// Moves the downloaded file to a uniquely-named `.jpg` so
    /// `UNNotificationAttachment` accepts it (it infers type from the path).
    private static func attachment(downloadedTo location: URL) -> UNNotificationAttachment? {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let destination = directory.appendingPathComponent("snapshot.jpg")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: destination)
            return try UNNotificationAttachment(identifier: "snapshot", url: destination)
        } catch {
            return nil
        }
    }
}
