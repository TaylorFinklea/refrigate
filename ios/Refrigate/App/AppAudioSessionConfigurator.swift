import AVFoundation
import OSLog
@preconcurrency import WebRTC

/// Seam over the live-audio session so the configurator stays unit-testable.
/// The production conformer is backed by WebRTC's `RTCAudioSession` (not raw
/// `AVAudioSession`): WebRTC owns the audio session, and mutating
/// `AVAudioSession.sharedInstance()` directly desyncs WebRTC's internal
/// activation refcount — itself a cause of silent (no-audio) live streams.
protocol AudioSessionConfiguring {
    func setCategory(
        _ category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) throws
    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws
}

/// `RTCAudioSession`-backed conformer. Every mutation is wrapped in
/// `lockForConfiguration()` (required, or the proxy setters fail with
/// `kRTCAudioSessionErrorLockRequired`). `setActive(false)` applies
/// `notifyOthersOnDeactivation` internally, so the `options` are ignored here.
struct RTCAudioSessionAdapter: AudioSessionConfiguring {
    func setCategory(
        _ category: AVAudioSession.Category,
        mode: AVAudioSession.Mode,
        options: AVAudioSession.CategoryOptions
    ) throws {
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        defer { session.unlockForConfiguration() }
        let config = RTCAudioSessionConfiguration.webRTC()
        config.category = category.rawValue
        config.mode = mode.rawValue
        config.categoryOptions = options
        try session.setConfiguration(config)
    }

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        let session = RTCAudioSession.sharedInstance()
        session.lockForConfiguration()
        defer { session.unlockForConfiguration() }
        try session.setActive(active)
    }
}

enum AppAudioSessionConfigurator {
    private static let log = Logger(subsystem: "dev.finklea.refrigate", category: "AudioSession")

    /// Configure category/mode/options at launch WITHOUT activating — activation
    /// is deferred to first unmute so launch doesn't grab audio focus.
    static func prepareForLiveAudio(session: AudioSessionConfiguring = RTCAudioSessionAdapter()) throws {
        try session.setCategory(.playAndRecord, mode: .videoChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
    }

    static func prepareForLiveAudioIfPossible(session: AudioSessionConfiguring = RTCAudioSessionAdapter()) {
        do {
            try prepareForLiveAudio(session: session)
        } catch {
            log.error("Failed to configure audio session: \(String(describing: error), privacy: .public)")
        }
    }

    /// Switch the (WebRTC-owned) session to media playback for recorded video —
    /// the camera-detail recorded scrubber and event clips, played via `AVPlayer`.
    /// The launch default is the live `.playAndRecord`/`.videoChat` voice-call
    /// category, which routes recorded audio through voice processing: quiet,
    /// mono, mis-routed. `.playback`/`.moviePlayback` gives full-fidelity media
    /// audio (AVPlayer activates the session implicitly, so no `setActive` here).
    /// Routed through the same `RTCAudioSession` adapter (not raw
    /// `AVAudioSession`) so WebRTC's internal config stays in sync. The caller
    /// MUST restore the live category via `prepareForLiveAudioIfPossible()` when
    /// recorded playback ends, or LIVE audio stays broken.
    static func prepareForRecordedPlayback(session: AudioSessionConfiguring = RTCAudioSessionAdapter()) throws {
        try session.setCategory(.playback, mode: .moviePlayback, options: [])
    }

    static func prepareForRecordedPlaybackIfPossible(session: AudioSessionConfiguring = RTCAudioSessionAdapter()) {
        do {
            try prepareForRecordedPlayback(session: session)
        } catch {
            log.error("Failed to configure recorded-playback audio session: \(String(describing: error), privacy: .public)")
        }
    }

    /// Activate/deactivate the live-audio session. Called off the main thread on
    /// first unmute (active) and on teardown (inactive); the configuration lock
    /// blocks, so this must not run on the main actor. `RTCAudioSession.setActive`
    /// has no options parameter and applies `notifyOthersOnDeactivation`
    /// internally on deactivate, so no options are passed through here.
    static func setLiveAudioActive(_ active: Bool, session: AudioSessionConfiguring = RTCAudioSessionAdapter()) {
        do {
            try session.setActive(active, options: [])
        } catch {
            log.error("Failed to \(active ? "activate" : "deactivate", privacy: .public) audio session: \(String(describing: error), privacy: .public)")
        }
    }
}
