import Foundation
import Observation

@MainActor
@Observable
final class CameraDetailViewModel {
    let camera: Camera
    var streamState: StreamState = .idle
    var muted: Bool = true
    var preferWebRTC: Bool = true

    let player: any StreamPlayer

    init(camera: Camera, player: any StreamPlayer) {
        self.camera = camera
        self.player = player
    }

    func start() {
        player.start()
        Task { [player] in
            for await state in player.states {
                await MainActor.run { self.streamState = state }
            }
        }
    }

    func stop() {
        player.stop()
    }

    func toggleMute() {
        muted.toggle()
        player.setMuted(muted)
    }
}
