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

    private var stateObservationTask: Task<Void, Never>?

    init(camera: Camera, coordinator: StreamCoordinator) {
        self.camera = camera
        self.coordinator = coordinator
    }

    func start() {
        coordinator.start(preferring: preferWebRTC ? .webrtc : .hls)
        observeCoordinator()
    }

    func stop() {
        stateObservationTask?.cancel()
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
        observeCoordinator()
    }

    private func observeCoordinator() {
        stateObservationTask?.cancel()
        stateObservationTask = Task { [coordinator] in
            for await state in coordinator.states {
                self.streamState = state
            }
        }
    }
}
