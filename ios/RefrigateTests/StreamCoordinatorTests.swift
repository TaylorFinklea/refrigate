import Testing
import UIKit
@testable import Refrigate

@MainActor
@Suite struct StreamCoordinatorTests {
    final class StubPlayer: StreamPlayer {
        let view = UIView()
        let states: AsyncStream<StreamState>
        let continuation: AsyncStream<StreamState>.Continuation
        var started = false
        var stopped = false

        init() {
            var c: AsyncStream<StreamState>.Continuation!
            self.states = AsyncStream { c = $0 }
            self.continuation = c
        }

        func start() { started = true }
        func stop() { stopped = true }
        func setMuted(_ muted: Bool) {}
    }

    @Test func picksPreferredPlayerInitially() {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(60))

        coordinator.start(preferring: .webrtc)

        #expect(coordinator.active === webrtc)
        #expect(webrtc.started)
        #expect(!hls.started)
    }

    @Test func fallsBackToHlsWhenPreferredFails() async throws {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(60))

        coordinator.start(preferring: .webrtc)
        webrtc.continuation.yield(.failed(reason: "no track"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(coordinator.active === hls)
        #expect(hls.started)
        #expect(webrtc.stopped)
    }

    @Test func staysOnWebRTCWhenNoFallbackIsConfigured() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .milliseconds(100))

        coordinator.start(preferring: .webrtc)
        webrtc.continuation.yield(.failed(reason: "signaling failed"))
        try await Task.sleep(for: .milliseconds(50))

        #expect(coordinator.active === webrtc)
        #expect(!webrtc.stopped)
    }

    @Test func timeoutDoesNotSwapWhenNoFallbackIsConfigured() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .milliseconds(100))

        coordinator.start(preferring: .webrtc)
        try await Task.sleep(for: .milliseconds(200))

        #expect(coordinator.active === webrtc)
        #expect(!webrtc.stopped)
    }

    @Test func fallsBackToHlsAfterHandshakeTimeout() async throws {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .milliseconds(100))

        coordinator.start(preferring: .webrtc)
        try await Task.sleep(for: .milliseconds(200))

        #expect(coordinator.active === hls)
        #expect(webrtc.stopped)
    }

    @Test func doesNotFallBackOncePlaying() async throws {
        let webrtc = StubPlayer()
        let hls = StubPlayer()
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .milliseconds(100))

        coordinator.start(preferring: .webrtc)
        webrtc.continuation.yield(.playing)
        try await Task.sleep(for: .milliseconds(200))

        #expect(coordinator.active === webrtc)
        #expect(!hls.started)
    }
}
