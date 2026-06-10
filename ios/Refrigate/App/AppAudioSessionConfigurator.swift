import AVFoundation
import OSLog

protocol AudioSessionConfiguring {
    func setCategory(
        _ category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) throws
    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws
}

extension AVAudioSession: AudioSessionConfiguring {}

enum AppAudioSessionConfigurator {
    private static let log = Logger(subsystem: "dev.finklea.refrigate", category: "AudioSession")

    static func prepareForLiveAudio(session: AudioSessionConfiguring = AVAudioSession.sharedInstance()) throws {
        try session.setCategory(.playAndRecord, mode: .videoChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
    }

    static func prepareForLiveAudioIfPossible(session: AudioSessionConfiguring = AVAudioSession.sharedInstance()) {
        do {
            try prepareForLiveAudio(session: session)
        } catch {
            log.error("Failed to configure audio session: \(String(describing: error), privacy: .public)")
        }
    }
}
