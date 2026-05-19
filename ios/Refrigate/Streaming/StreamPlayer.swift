import UIKit

enum StreamState: Equatable, Sendable {
    case idle
    case connecting
    case playing
    case failed(reason: String)
}

@MainActor
protocol StreamPlayer: AnyObject {
    /// The view that should be embedded by the SwiftUI hosting surface.
    var view: UIView { get }

    /// Begin connecting + playback.
    func start()

    /// Stop and tear down resources.
    func stop()

    /// Toggle audio.
    func setMuted(_ muted: Bool)

    /// AsyncStream of the player's state for SwiftUI to observe.
    var states: AsyncStream<StreamState> { get }
}
