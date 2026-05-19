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
    private let hls: any StreamPlayer
    private let fallbackAfter: Duration

    private var fallbackTask: Task<Void, Never>?
    private var stateBridgeTask: Task<Void, Never>?

    init(webrtc: any StreamPlayer, hls: any StreamPlayer, fallbackAfter: Duration = .seconds(4)) {
        self.webrtc = webrtc
        self.hls = hls
        self.fallbackAfter = fallbackAfter
    }

    func start(preferring preference: Preference) {
        let chosen: any StreamPlayer = preference == .webrtc ? webrtc : hls
        let alternate: any StreamPlayer = preference == .webrtc ? hls : webrtc
        active = chosen
        chosen.start()

        stateBridgeTask?.cancel()
        stateBridgeTask = Task { [weak self, chosen, alternate] in
            for await state in chosen.states {
                guard let self else { return }
                switch state {
                case .failed:
                    await MainActor.run { self.swap(to: alternate) }
                    return
                case .playing:
                    await MainActor.run { self.fallbackTask?.cancel() }
                default:
                    break
                }
            }
        }

        fallbackTask?.cancel()
        fallbackTask = Task { [weak self, alternate] in
            try? await Task.sleep(for: self?.fallbackAfter ?? .seconds(4))
            guard let self, !Task.isCancelled else { return }
            await MainActor.run {
                if self.active !== alternate {
                    self.swap(to: alternate)
                }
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

    private func swap(to alternate: any StreamPlayer) {
        active?.stop()
        active = alternate
        alternate.start()
    }
}
