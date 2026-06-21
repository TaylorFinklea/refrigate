import Testing
import UIKit
@testable import Refrigate

@MainActor
@Suite struct StreamCoordinatorTests {
    final class StubPlayer: StreamPlayer {
        let view = UIView()
        let states: AsyncStream<StreamState>
        let continuation: AsyncStream<StreamState>.Continuation
        private(set) var startCount = 0
        private(set) var stopCount = 0
        private(set) var mutedHistory: [Bool] = []
        /// When true, `stop()` emits `.idle` (like the real player) so tests can
        /// catch a terminal `.idle` clobbering a coordinator-yielded `.failed`.
        var emitsIdleOnStop = false
        var started: Bool { startCount > 0 }
        var stopped: Bool { stopCount > 0 }

        init() {
            var c: AsyncStream<StreamState>.Continuation!
            self.states = AsyncStream { c = $0 }
            self.continuation = c
        }

        func start() { startCount += 1 }
        func stop() {
            stopCount += 1
            if emitsIdleOnStop { continuation.yield(.idle) }
        }
        func setMuted(_ muted: Bool) { mutedHistory.append(muted) }
    }

    /// Reconnect with a tiny fixed backoff so tests don't wait real seconds.
    private static func fastBackoff(_ attempt: Int) -> Duration { .milliseconds(10) }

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

    // MARK: - Negotiation deadline + auto-reconnect (no fallback configured)

    @Test func reconnectsWebRTCAfterFailureWhenNoFallback() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(
            webrtc: webrtc, fallbackAfter: .seconds(60),
            maxReconnectAttempts: 3, reconnectDelay: Self.fastBackoff
        )

        coordinator.start(preferring: .webrtc)
        webrtc.continuation.yield(.failed(reason: "signaling dropped"))
        try await Task.sleep(for: .milliseconds(60))

        // Stays on webrtc but is torn down and restarted (a reconnect), not left frozen.
        #expect(coordinator.active === webrtc)
        #expect(webrtc.startCount == 2)
        #expect(webrtc.stopCount == 1)
    }

    @Test func reconnectsAfterHandshakeTimeoutWhenNoFallback() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(
            webrtc: webrtc, fallbackAfter: .milliseconds(60),
            maxReconnectAttempts: 3, reconnectDelay: Self.fastBackoff
        )

        coordinator.start(preferring: .webrtc)
        try await Task.sleep(for: .milliseconds(120))

        #expect(coordinator.active === webrtc)
        #expect(webrtc.startCount == 2)
    }

    @Test func resetsReconnectBudgetOncePlaying() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(
            webrtc: webrtc, fallbackAfter: .seconds(60),
            maxReconnectAttempts: 1, reconnectDelay: Self.fastBackoff
        )

        coordinator.start(preferring: .webrtc)
        // First drop consumes the single reconnect, which then connects.
        webrtc.continuation.yield(.failed(reason: "blip 1"))
        try await Task.sleep(for: .milliseconds(40))
        webrtc.continuation.yield(.playing)
        try await Task.sleep(for: .milliseconds(20))
        // A later drop must get a fresh reconnect budget, not be exhausted.
        webrtc.continuation.yield(.failed(reason: "blip 2"))
        try await Task.sleep(for: .milliseconds(40))

        #expect(coordinator.active === webrtc)
        #expect(webrtc.startCount == 3)  // initial + reconnect-1 + reconnect-2
    }

    @Test func yieldsFailedWhenReconnectDisabledAndNoFallback() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(
            webrtc: webrtc, fallbackAfter: .seconds(60), maxReconnectAttempts: 0
        )
        var seen: [StreamState] = []
        coordinator.start(preferring: .webrtc)
        // Read `states` AFTER start() — start() recreates the single-consumer
        // channel, matching production's observeCoordinator order.
        let observe = Task { for await s in coordinator.states { seen.append(s) } }
        webrtc.continuation.yield(.failed(reason: "dead"))
        try await Task.sleep(for: .milliseconds(50))
        observe.cancel()

        #expect(seen.contains(.failed(reason: "dead")))
        #expect(webrtc.startCount == 1)  // no reconnect attempted
    }

    @Test func finalStateIsFailedNotIdleAfterExhaustion() async throws {
        // The player's terminal `.idle` (from stop()) must not be forwarded over
        // the combined stream after the coordinator yields the user-facing
        // `.failed`, or the UI shows neither error nor Retry.
        let webrtc = StubPlayer()
        webrtc.emitsIdleOnStop = true
        let coordinator = StreamCoordinator(webrtc: webrtc, fallbackAfter: .seconds(60), maxReconnectAttempts: 0)
        var seen: [StreamState] = []
        coordinator.start(preferring: .webrtc)
        // Read `states` AFTER start() — start() recreates the single-consumer
        // channel, matching production's observeCoordinator order.
        let observe = Task { for await s in coordinator.states { seen.append(s) } }
        webrtc.continuation.yield(.failed(reason: "dead"))
        try await Task.sleep(for: .milliseconds(60))
        observe.cancel()

        #expect(seen.last == .failed(reason: "dead"))
    }

    @Test func reAppliesMuteToReconnectedPlayer() async throws {
        // After an auto-reconnect, the user's mute/unmute preference must be
        // re-applied so an unmuted stream doesn't come back silent.
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(
            webrtc: webrtc, fallbackAfter: .seconds(60),
            maxReconnectAttempts: 3, reconnectDelay: Self.fastBackoff
        )

        coordinator.start(preferring: .webrtc)
        coordinator.setMuted(false)                       // user unmutes -> 1 setMuted
        webrtc.continuation.yield(.failed(reason: "blip"))
        try await Task.sleep(for: .milliseconds(40))       // reconnect restarts the player
        webrtc.continuation.yield(.playing)                // reconnected stream plays
        try await Task.sleep(for: .milliseconds(20))

        // The reconnect's `.playing` must re-apply the cached unmute — a second
        // setMuted call — not just leave the explicit one from before the drop.
        #expect(webrtc.mutedHistory.count >= 2)
        #expect(webrtc.mutedHistory.last == false)
    }

    @Test func yieldsFailedAfterExhaustingReconnects() async throws {
        let webrtc = StubPlayer()
        let coordinator = StreamCoordinator(
            webrtc: webrtc, fallbackAfter: .milliseconds(30),
            maxReconnectAttempts: 2, reconnectDelay: Self.fastBackoff
        )
        var sawFailed = false
        coordinator.start(preferring: .webrtc)
        let observe = Task {
            for await s in coordinator.states { if case .failed = s { sawFailed = true } }
        }
        // Never yields .playing; deadline keeps firing until reconnects exhaust.
        try await Task.sleep(for: .milliseconds(300))
        observe.cancel()

        #expect(sawFailed)
        #expect(webrtc.startCount == 3)  // initial + 2 reconnects, then give up
    }
}
