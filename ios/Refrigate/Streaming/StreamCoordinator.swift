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
    private let hls: (any StreamPlayer)?
    private let fallbackAfter: Duration
    private let maxReconnectAttempts: Int
    private let reconnectDelay: @MainActor (Int) -> Duration

    private var deadlineTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var stateBridgeTask: Task<Void, Never>?
    private var reconnectAttempt = 0
    /// Bumped on every connect attempt. The deadline and bridge for an attempt
    /// capture their generation; a failure whose generation is stale (already
    /// superseded) is ignored — so one logical failure can't be handled twice
    /// (deadline fire + player `.failed`) and double-spend the reconnect budget.
    private var generation = 0
    /// The user's mute intent, re-applied to each (re)connected player on
    /// `.playing` so a reconnect doesn't come back silently muted.
    private var muted = true

    /// Combined state stream — yields the active player's state plus transition
    /// events when the coordinator swaps players or reconnects. Consumers observe
    /// this stream and never need to know which underlying player is active.
    ///
    /// `AsyncStream` is single-consumer: a stream created once and re-iterated
    /// after a `stop()`/`start()` cycle (the view model's `restart()`) can wedge
    /// — the new consumer may never receive values. `start()` recreates the
    /// channel (`resetStateChannel()`) so each observation begins fresh, which is
    /// why this is no longer a `let`. Consumers must re-read `states` after each
    /// `start()` — production's `observeCoordinator()` does (it reads it after
    /// calling `start()`).
    private(set) var states: AsyncStream<StreamState>
    private var stateContinuation: AsyncStream<StreamState>.Continuation

    init(
        webrtc: any StreamPlayer,
        hls: (any StreamPlayer)? = nil,
        fallbackAfter: Duration = .seconds(4),
        maxReconnectAttempts: Int = 3,
        reconnectDelay: @escaping @MainActor (Int) -> Duration = StreamCoordinator.defaultBackoff
    ) {
        self.webrtc = webrtc
        self.hls = hls
        self.fallbackAfter = fallbackAfter
        self.maxReconnectAttempts = maxReconnectAttempts
        self.reconnectDelay = reconnectDelay
        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        self.stateContinuation = continuation
    }

    /// Exponential backoff capped at 8s: attempt 1 → 2s, 2 → 4s, 3+ → 8s.
    static func defaultBackoff(_ attempt: Int) -> Duration {
        .seconds(min(8, 1 << max(1, attempt)))
    }

    func start(preferring preference: Preference) {
        // Recreate the state channel before a fresh observation begins, so a new
        // consumer after a stop()/start() cycle iterates a fresh single-consumer
        // stream instead of the wedged prior one. Stale tasks from a prior cycle
        // (if start() was called without a stop()) are neutralised by the
        // generation guard in beginConnect; finishing the old continuation makes
        // their yields no-ops.
        resetStateChannel()
        reconnectAttempt = 0
        beginConnect(preferring: preference)
    }

    func stop() {
        // Bump the generation so any reconnect task that slips past its
        // cancellation (TOCTOU during backoff) is dropped by the generation guard.
        generation += 1
        deadlineTask?.cancel()
        reconnectTask?.cancel()
        stateBridgeTask?.cancel()
        active?.stop()
        active = nil
    }

    func setMuted(_ muted: Bool) {
        self.muted = muted
        active?.setMuted(muted)
    }

    /// Replace the combined state channel so an observation begun after a
    /// stop()/start() cycle iterates a fresh single-consumer stream rather than
    /// the prior (possibly wedged) one. Called at the top of every `start()`.
    private func resetStateChannel() {
        stateContinuation.finish()
        var continuation: AsyncStream<StreamState>.Continuation!
        states = AsyncStream { continuation = $0 }
        stateContinuation = continuation
    }

    // MARK: - Connect / bridge / deadline

    private func beginConnect(preferring preference: Preference) {
        let chosen: any StreamPlayer = if preference == .hls, let hls { hls } else { webrtc }
        let alternate: (any StreamPlayer)? = if chosen === webrtc { hls } else { webrtc }
        active = chosen
        generation += 1
        let gen = generation
        stateContinuation.yield(.connecting)
        chosen.start()
        bridgeStates(of: chosen, alternate: alternate, generation: gen)
        armDeadline(alternate: alternate, generation: gen)
    }

    /// Stream the active player's states to the combined stream. `.playing`
    /// cancels the deadline, resets the reconnect budget, and re-applies the
    /// mute intent; `.failed` routes through `handleFailure` so a transient drop
    /// becomes a bounded reconnect (surfaced as `.connecting`) rather than a
    /// user-facing failure. The generation + identity guards drop states from a
    /// superseded attempt (after a swap/reconnect reassigns `active`).
    private func bridgeStates(of chosen: any StreamPlayer, alternate: (any StreamPlayer)?, generation gen: Int) {
        stateBridgeTask?.cancel()
        stateBridgeTask = Task { [weak self, chosen, alternate, gen] in
            for await state in chosen.states {
                guard let self, gen == self.generation, chosen === self.active else { return }
                switch state {
                case .failed(let reason):
                    self.handleFailure(alternate: alternate, reason: reason, generation: gen)
                    return
                case .playing:
                    self.deadlineTask?.cancel()
                    self.reconnectAttempt = 0
                    self.active?.setMuted(self.muted)
                    self.stateContinuation.yield(.playing)
                case .connecting:
                    self.stateContinuation.yield(.connecting)
                case .idle:
                    self.stateContinuation.yield(.idle)
                }
            }
        }
    }

    /// Arm the connect deadline. Unlike the previous implementation this arms
    /// even with no alternate configured, so a hung handshake on the only
    /// player still resolves (to a reconnect or, once exhausted, `.failed`)
    /// instead of spinning forever.
    private func armDeadline(alternate: (any StreamPlayer)?, generation gen: Int) {
        deadlineTask?.cancel()
        let timeout = fallbackAfter
        deadlineTask = Task { [weak self, alternate, gen] in
            try? await Task.sleep(for: timeout)
            guard let self, !Task.isCancelled, gen == self.generation else { return }
            // The bridge cancels this task on `.playing`, so reaching here means
            // the connect never produced a frame in time.
            self.handleFailure(alternate: alternate, reason: "Live stream timed out.", generation: gen)
        }
    }

    // MARK: - Failure handling

    private func handleFailure(alternate: (any StreamPlayer)?, reason: String, generation gen: Int) {
        // Stale failure for an already-superseded attempt — ignore.
        guard gen == generation else { return }
        // Consume this attempt: any other failure source for it (the deadline or
        // a duplicate player `.failed`) is now stale and will be ignored.
        generation += 1
        let next = generation
        deadlineTask?.cancel()
        stateBridgeTask?.cancel()

        // Legacy alternate path (e.g. HLS for future recordings): swap once.
        if let alternate, active !== alternate {
            swap(to: alternate, generation: next)
            return
        }

        // No alternate (live view): bounded reconnect of the same player.
        if reconnectAttempt < maxReconnectAttempts {
            reconnectAttempt += 1
            stateContinuation.yield(.connecting)
            let delay = reconnectDelay(reconnectAttempt)
            reconnectTask?.cancel()
            reconnectTask = Task { [weak self, next] in
                try? await Task.sleep(for: delay)
                guard let self, !Task.isCancelled, next == self.generation else { return }
                self.restartActive(generation: next)
            }
        } else {
            // The bridge is already cancelled (above), so the player's terminal
            // `.idle` from stop() can't be forwarded over this `.failed`.
            stateContinuation.yield(.failed(reason: reason))
            active?.stop()
        }
    }

    private func restartActive(generation gen: Int) {
        guard gen == generation, let player = active else { return }
        stateBridgeTask?.cancel()
        player.stop()
        player.start()
        bridgeStates(of: player, alternate: nil, generation: gen)
        armDeadline(alternate: nil, generation: gen)
    }

    private func swap(to next: any StreamPlayer, generation gen: Int) {
        stateBridgeTask?.cancel()
        active?.stop()
        active = next
        stateContinuation.yield(.connecting)
        next.start()
        bridgeStates(of: next, alternate: nil, generation: gen)
        armDeadline(alternate: nil, generation: gen)
    }

    deinit {
        stateContinuation.finish()
    }
}
