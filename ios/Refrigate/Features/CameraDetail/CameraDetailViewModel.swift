import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class CameraDetailViewModel {
    let camera: Camera
    var streamState: StreamState = .idle
    var muted: Bool = true

    private let coordinator: StreamCoordinator
    var playerView: UIView { coordinator.active?.view ?? placeholder }
    /// Transparent so the snapshot fallback in CameraDetailScreen shows
    /// through while the coordinator is idle / between player swaps.
    private let placeholder: UIView = {
        let v = UIView()
        v.backgroundColor = .clear
        return v
    }()

    private var stateObservationTask: Task<Void, Never>?

    init(camera: Camera, coordinator: StreamCoordinator) {
        self.camera = camera
        self.coordinator = coordinator
    }

    func start() {
        coordinator.start(preferring: .webrtc)
        observeCoordinator()
    }

    func stop() {
        stateObservationTask?.cancel()
        coordinator.stop()
    }

    /// User-driven recovery from a failed stream. The previous coordinator
    /// state is torn down, then start() re-runs with the current preference
    /// so a transient network blip doesn't leave the view stranded.
    func restart() {
        stop()
        start()
    }

    func toggleMute() {
        muted.toggle()
        coordinator.setMuted(muted)
    }

    private func observeCoordinator() {
        stateObservationTask?.cancel()
        stateObservationTask = Task { [weak self, coordinator] in
            for await state in coordinator.states {
                guard let self else { return }
                self.streamState = state
            }
        }
    }
}
