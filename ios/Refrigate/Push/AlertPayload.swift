import Foundation

/// The `refrigate` object carried by an APNs alert push from the notifier
/// service. Decoded from a notification's `userInfo` dictionary — see the
/// Phase 2 payload contract.
struct AlertPayload: Equatable {
    let reviewID: String?
    let camera: String?
    let eventID: String?
    let imageURL: URL?

    /// Returns nil when `userInfo` carries no `refrigate` object — i.e. the
    /// notification didn't originate from the Refrigate notifier.
    init?(userInfo: [AnyHashable: Any]) {
        guard let refrigate = userInfo["refrigate"] as? [String: Any] else { return nil }
        self.reviewID = refrigate["reviewId"] as? String
        self.camera = refrigate["camera"] as? String
        self.eventID = refrigate["eventId"] as? String
        if let string = refrigate["imageURL"] as? String {
            self.imageURL = URL(string: string)
        } else {
            self.imageURL = nil
        }
    }
}
