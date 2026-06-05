import Foundation
import UIKit

@MainActor
final class StreamCoordinator {
    enum Preference: Equatable {
        case webrtc
        case hls
    }

    private(set) var active: (any StreamPlayer)?
    private let webrtc: any StreamPlayer
    private let hls: (any StreamPlayer)?
    private let fallbackAfter: Duration

    private var fallbackTask: Task<Void, Never>?
    private var stateBridgeTask: Task<Void, Never>?

    /// Combined state stream — yields the active player's state plus transition
    /// events when the coordinator swaps players. Consumers observe this single
    /// stream and never need to know which underlying player is active.
    let states: AsyncStream<StreamState>
    private let stateContinuation: AsyncStream<StreamState>.Continuation

    init(webrtc: any StreamPlayer, hls: (any StreamPlayer)? = nil, fallbackAfter: Duration = .seconds(4)) {
        self.webrtc = webrtc
        self.hls = hls
        self.fallbackAfter = fallbackAfter
        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        self.stateContinuation = continuation
    }

    func start(preferring preference: Preference) {
        let chosen: any StreamPlayer = if preference == .hls, let hls { hls } else { webrtc }
        let alternate: (any StreamPlayer)? = if chosen === webrtc { hls } else { webrtc }
        active = chosen
        stateContinuation.yield(.connecting)
        chosen.start()
        bridgeStates(of: chosen, alternate: alternate)

        fallbackTask?.cancel()
        guard let alternate else { return }
        fallbackTask = Task { [weak self, alternate] in
            try? await Task.sleep(for: self?.fallbackAfter ?? .seconds(4))
            guard let self, !Task.isCancelled else { return }
            if self.active !== alternate {
                self.swap(to: alternate, alternate: nil)
            }
        }
    }

    func stop() {
        fallbackTask?.cancel()
        stateBridgeTask?.cancel()
        active?.stop()
        active = nil
    }

    func setMuted(_ muted: Bool) {
        active?.setMuted(muted)
    }

    /// Stream the chosen player's states to the coordinator's combined stream.
    /// On `.failed` swap to the alternate (if any); on `.playing` cancel the
    /// fallback timer. The `chosen === self.active` re-check guards against
    /// a stale-state forward after a swap: the old player can emit one more
    /// state between when swap() reassigns `active` and when the new bridge
    /// cancels this task, and yielding that stale state would leak the prior
    /// player's lifecycle into the combined stream.
    private func bridgeStates(of chosen: any StreamPlayer, alternate: (any StreamPlayer)?) {
        stateBridgeTask?.cancel()
        stateBridgeTask = Task { [weak self, chosen, alternate] in
            for await state in chosen.states {
                guard let self, chosen === self.active else { return }
                self.stateContinuation.yield(state)
                switch state {
                case .failed:
                    if let alternate {
                        self.swap(to: alternate, alternate: nil)
                    }
                    return
                case .playing:
                    self.fallbackTask?.cancel()
                default:
                    break
                }
            }
        }
    }

    private func swap(to next: any StreamPlayer, alternate: (any StreamPlayer)?) {
        // Cancel the bridge first so the prior player's pending state (if
        // any) can't get forwarded after we reassign `active`.
        stateBridgeTask?.cancel()
        active?.stop()
        active = next
        stateContinuation.yield(.connecting)
        next.start()
        bridgeStates(of: next, alternate: alternate)
    }
}
