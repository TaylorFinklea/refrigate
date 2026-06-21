import AVFoundation
import Testing
@testable import Refrigate

@Suite struct AudioSessionConfiguratorTests {
    final class RecordingAudioSession: AudioSessionConfiguring {
        var category: AVAudioSession.Category?
        var mode: AVAudioSession.Mode?
        var options: AVAudioSession.CategoryOptions?
        var activeCalls: [(active: Bool, options: AVAudioSession.SetActiveOptions)] = []

        func setCategory(
            _ category: AVAudioSession.Category,
            mode: AVAudioSession.Mode,
            options: AVAudioSession.CategoryOptions
        ) throws {
            self.category = category
            self.mode = mode
            self.options = options
        }

        func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
            activeCalls.append((active, options))
        }
    }

    @Test func preparesLiveAudioRouting() throws {
        let session = RecordingAudioSession()

        try AppAudioSessionConfigurator.prepareForLiveAudio(session: session)

        #expect(session.category == .playAndRecord)
        #expect(session.mode == .videoChat)
        #expect(session.options?.contains(.defaultToSpeaker) == true)
        #expect(session.options?.contains(.allowBluetoothHFP) == true)
    }

    @Test func doesNotActivateAudioSessionAtLaunch() throws {
        let session = RecordingAudioSession()

        try AppAudioSessionConfigurator.prepareForLiveAudio(session: session)

        #expect(session.activeCalls.isEmpty)
    }

    @Test func activatesLiveAudio() {
        let session = RecordingAudioSession()

        AppAudioSessionConfigurator.setLiveAudioActive(true, session: session)

        #expect(session.activeCalls.count == 1)
        #expect(session.activeCalls.first?.active == true)
    }

    @Test func deactivatesLiveAudio() {
        let session = RecordingAudioSession()

        AppAudioSessionConfigurator.setLiveAudioActive(false, session: session)

        #expect(session.activeCalls.first?.active == false)
    }

    @Test func preparesRecordedPlaybackRouting() throws {
        let session = RecordingAudioSession()

        try AppAudioSessionConfigurator.prepareForRecordedPlayback(session: session)

        #expect(session.category == .playback)
        #expect(session.mode == .moviePlayback)
        #expect(session.options == [])
    }

    @Test func doesNotActivateSessionForRecordedPlayback() throws {
        let session = RecordingAudioSession()

        try AppAudioSessionConfigurator.prepareForRecordedPlayback(session: session)

        #expect(session.activeCalls.isEmpty)
    }

    @Test func restoresLiveCategoryAfterRecordedPlayback() throws {
        let session = RecordingAudioSession()

        try AppAudioSessionConfigurator.prepareForRecordedPlayback(session: session)
        #expect(session.category == .playback)

        AppAudioSessionConfigurator.prepareForLiveAudioIfPossible(session: session)

        #expect(session.category == .playAndRecord)
        #expect(session.mode == .videoChat)
    }
}
