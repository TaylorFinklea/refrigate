import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class CameraDetailViewModel {
    let camera: Camera
    var streamState: StreamState = .idle
    var muted: Bool = true
    var preferWebRTC: Bool = true

    private let coordinator: StreamCoordinator
    var playerView: UIView { coordinator.active?.view ?? placeholder }
    private let placeholder = UIView()

    init(camera: Camera, coordinator: StreamCoordinator) {
        self.camera = camera
        self.coordinator = coordinator
    }

    func start() {
        coordinator.start(preferring: preferWebRTC ? .webrtc : .hls)
        observeState()
    }

    func stop() {
        coordinator.stop()
    }

    func toggleMute() {
        muted.toggle()
        coordinator.setMuted(muted)
    }

    func togglePreference() {
        preferWebRTC.toggle()
        coordinator.stop()
        coordinator.start(preferring: preferWebRTC ? .webrtc : .hls)
        observeState()
    }

    private func observeState() {
        guard let player = coordinator.active else { return }
        Task { [player] in
            for await state in player.states {
                self.streamState = state
            }
        }
    }
}
