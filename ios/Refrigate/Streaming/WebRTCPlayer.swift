import Foundation
import OSLog
import UIKit
@preconcurrency import WebRTC

private let log = Logger(subsystem: "dev.finklea.refrigate", category: "WebRTC")

@MainActor
final class WebRTCPlayer: NSObject, StreamPlayer {
    /// WebSocket URL for go2rtc signaling, e.g. wss://host/live/webrtc/api/ws?src=camera
    let signalingURL: URL
    let view: UIView

    private let factory: RTCPeerConnectionFactory
    private var peerConnection: RTCPeerConnection?
    private let videoView: RTCMTLVideoView
    private var remoteVideoTrack: RTCVideoTrack?

    private let urlSession: URLSession
    /// Reused across every signaling message instead of allocating a fresh
    /// coder per receive/send.
    private let jsonDecoder = JSONDecoder()
    private let jsonEncoder = JSONEncoder()
    private var socket: URLSessionWebSocketTask?
    private var connectTask: Task<Void, Never>?
    private var receiveLoopTask: Task<Void, Never>?
    private var pcDelegate: PeerConnectionDelegate?
    private var videoDelegate: VideoViewDelegate?

    /// `.playing` is yielded on the first decoded frame (via the video view's
    /// `didChangeVideoSize`), not on track-attach — a track can attach yet never
    /// deliver frames, which would otherwise read as a healthy (frozen) stream.
    private var firstFrameSeen = false
    /// Grace timer for a transient ICE `.disconnected` (WebRTC often recovers
    /// within seconds on Wi-Fi/cellular handoff or AP roam).
    private var disconnectGraceTask: Task<Void, Never>?
    /// Suppress the self-inflicted `.closed`/`.disconnected` callbacks that our
    /// own `teardown()` provokes from surfacing as a spurious failure.
    private var isTearingDown = false

    /// Audio activation runs off the main actor — `RTCAudioSession`'s
    /// `lockForConfiguration` blocks until acquired.
    private let audioQueue = DispatchQueue(label: "dev.finklea.refrigate.webrtc.audio")
    private var audioActivated = false

    /// Serial chain for outbound ICE candidates so each `sendLocalCandidate`
    /// doesn't spawn an unbounded, untracked Task that can outlive teardown.
    /// Tracked + cancelled in `teardown()`.
    private var candidateSendTask: Task<Void, Never>?

    private var stateContinuation: AsyncStream<StreamState>.Continuation
    private(set) var states: AsyncStream<StreamState>

    /// `videoContentMode` controls how the frame fills the view: `.scaleAspectFit`
    /// (full frame, default — the detail/live surface) or `.scaleAspectFill` (fill +
    /// crop edges — the live wall tiles).
    init(signalingURL: URL, videoContentMode: UIView.ContentMode = .scaleAspectFit) {
        self.signalingURL = signalingURL

        // RTCInitializeSSL/RTCCleanupSSL are process-wide. Coupling them to
        // each player's init/deinit invokes them repeatedly as users browse
        // cameras and can race with an existing connection. Init once at
        // first instantiation; never clean up — there's nothing to release
        // until the app terminates.
        _ = Self.sslInitOnce
        let encoder = RTCDefaultVideoEncoderFactory()
        let decoder = RTCDefaultVideoDecoderFactory()
        self.factory = RTCPeerConnectionFactory(encoderFactory: encoder, decoderFactory: decoder)

        let mtl = RTCMTLVideoView()
        mtl.videoContentMode = videoContentMode
        // Transparent so a snapshot rendered behind the Metal view shows
        // through until the first decoded frame arrives. Without this the
        // Metal view paints solid black between init and first-frame
        // delivery (forever, in the simulator's case).
        mtl.backgroundColor = .clear
        self.videoView = mtl
        self.view = mtl

        // Use URLSession.shared so the frigate_token cookie is automatically attached
        // to the WebSocket upgrade request.
        self.urlSession = URLSession.shared

        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        self.stateContinuation = continuation
        super.init()

        // RTCMTLVideoView.delegate is weak — retain the delegate for the
        // player's lifetime. The first `didChangeVideoSize` is the first
        // decoded frame (the renderer adapter calls setSize only on first
        // frame + resolution changes), so it drives the `.playing` state.
        let videoDelegate = VideoViewDelegate()
        videoDelegate.player = self
        videoView.delegate = videoDelegate
        self.videoDelegate = videoDelegate
    }

    private static let sslInitOnce: Void = {
        RTCInitializeSSL()
    }()

    func start() {
        // Idempotent: tear down any prior connection first (covers a double
        // start — e.g. a scenePhase `.active` edge with no intervening stop —
        // which would otherwise leak the old peer connection + socket), then
        // start on a FRESH state channel so no event buffered from the previous
        // connection (a duplicate `.failed`, a terminal `.idle`) can replay into
        // the next connection's bridge.
        teardown()
        resetStateChannel()
        isTearingDown = false
        firstFrameSeen = false
        stateContinuation.yield(.connecting)
        log.info("WebRTC.start url=\(self.signalingURL.absoluteString, privacy: .public)")
        connectTask = Task { [weak self] in
            do {
                try await self?.connect()
                log.info("WebRTC.connect succeeded")
            } catch {
                // teardown() cancels this task; if a later start() superseded
                // this connect, don't yield a stale .failed onto the fresh
                // channel or tear down the new connection.
                guard let self, !self.isTearingDown, !Task.isCancelled else { return }
                let reason = describe(error)
                log.error("WebRTC.connect failed: \(reason, privacy: .public)")
                self.stateContinuation.yield(.failed(reason: "WebRTC: \(reason)"))
                self.teardown()
            }
        }
    }

    func stop() {
        teardown()
        stateContinuation.yield(.idle)
    }

    func setMuted(_ muted: Bool) {
        guard let connection = peerConnection else { return }
        // Activate the audio session on the first unmute (one-shot — the
        // activate must be balanced by exactly one deactivate in teardown).
        if !muted && !audioActivated {
            audioActivated = true
            audioQueue.async { AppAudioSessionConfigurator.setLiveAudioActive(true) }
        }
        for transceiver in connection.transceivers where transceiver.mediaType == .audio {
            transceiver.receiver.track?.isEnabled = !muted
        }
    }

    // MARK: - Connection flow

    private func connect() async throws {
        let connection = try makePeerConnection()
        self.peerConnection = connection

        // Open WebSocket with cookie auth (URLSession.shared shares HTTPCookieStorage).
        let socket = urlSession.webSocketTask(with: signalingURL)
        socket.resume()
        self.socket = socket

        // Start the receive loop before sending the offer so we don't miss the answer
        // or candidate messages that arrive immediately.
        startReceiveLoop()

        // Build and send the offer.
        let offer = try await createOffer(for: connection)
        try await setLocalDescription(offer, on: connection)
        try await send(message: SignalMessage(type: "webrtc/offer", value: offer.sdp))
        log.info("WebRTC sent offer (\(offer.sdp.count) bytes)")
    }

    private func makePeerConnection() throws -> RTCPeerConnection {
        let config = RTCConfiguration()
        config.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        config.sdpSemantics = .unifiedPlan
        config.iceTransportPolicy = .all

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

        let delegate = PeerConnectionDelegate()
        guard let connection = factory.peerConnection(with: config, constraints: constraints, delegate: delegate) else {
            throw WebRTCError.factoryReturnedNil
        }
        self.pcDelegate = delegate
        delegate.player = self

        let videoInit = RTCRtpTransceiverInit()
        videoInit.direction = .recvOnly
        connection.addTransceiver(of: .video, init: videoInit)

        let audioInit = RTCRtpTransceiverInit()
        audioInit.direction = .recvOnly
        connection.addTransceiver(of: .audio, init: audioInit)

        return connection
    }

    private func createOffer(for connection: RTCPeerConnection) async throws -> RTCSessionDescription {
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { cont in
            connection.offer(for: constraints) { sdp, error in
                if let error { cont.resume(throwing: error); return }
                guard let sdp else { cont.resume(throwing: WebRTCError.offerCreationReturnedNoSDP); return }
                cont.resume(returning: sdp)
            }
        }
    }

    private func setLocalDescription(_ sdp: RTCSessionDescription, on connection: RTCPeerConnection) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.setLocalDescription(sdp) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }
    }

    private func setRemoteDescription(_ sdp: RTCSessionDescription, on connection: RTCPeerConnection) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.setRemoteDescription(sdp) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }
    }

    // MARK: - WebSocket I/O

    private func startReceiveLoop() {
        receiveLoopTask?.cancel()
        receiveLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let socket = self.socket else { return }
                do {
                    let message = try await socket.receive()
                    try await self.handle(message: message)
                } catch {
                    // Our own teardown() cancels this socket — don't surface
                    // that as a (duplicate) failure on top of the one teardown
                    // was called for.
                    guard !self.isTearingDown, !Task.isCancelled else { return }
                    let reason = describe(error)
                    log.error("WebSocket receive failed: \(reason, privacy: .public)")
                    self.stateContinuation.yield(.failed(reason: "WebRTC: signaling channel closed: \(reason)"))
                    // Tear down so the peer connection, video track, and
                    // socket don't leak when the channel closes.
                    self.teardown()
                    return
                }
            }
        }
    }

    private func handle(message: URLSessionWebSocketTask.Message) async throws {
        let data: Data
        switch message {
        case .data(let d): data = d
        case .string(let s): data = Data(s.utf8)
        @unknown default: return
        }
        let decoded: SignalMessage
        do {
            decoded = try jsonDecoder.decode(SignalMessage.self, from: data)
        } catch {
            log.warning("WebRTC received non-JSON message; ignoring (\(data.count) bytes)")
            return
        }
        log.info("WebRTC <- \(decoded.type, privacy: .public)")
        switch decoded.type {
        case "webrtc/offer":
            // Server-initiated offer — go2rtc usually answers, not offers, but handle just in case.
            guard let pc = peerConnection else { return }
            let offer = RTCSessionDescription(type: .offer, sdp: decoded.value)
            try await setRemoteDescription(offer, on: pc)
            let answer = try await createAnswer(for: pc)
            try await setLocalDescription(answer, on: pc)
            try await send(message: SignalMessage(type: "webrtc/answer", value: answer.sdp))
        case "webrtc/answer":
            guard let pc = peerConnection else { return }
            let answer = RTCSessionDescription(type: .answer, sdp: decoded.value)
            try await setRemoteDescription(answer, on: pc)
        case "webrtc/candidate":
            guard !decoded.value.isEmpty else { return }
            let candidate = RTCIceCandidate(sdp: decoded.value, sdpMLineIndex: 0, sdpMid: nil)
            try await addRemoteCandidate(candidate)
        default:
            log.debug("WebRTC ignored message type: \(decoded.type, privacy: .public)")
        }
    }

    private func createAnswer(for connection: RTCPeerConnection) async throws -> RTCSessionDescription {
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { cont in
            connection.answer(for: constraints) { sdp, error in
                if let error { cont.resume(throwing: error); return }
                guard let sdp else { cont.resume(throwing: WebRTCError.offerCreationReturnedNoSDP); return }
                cont.resume(returning: sdp)
            }
        }
    }

    private func addRemoteCandidate(_ candidate: RTCIceCandidate) async throws {
        guard let pc = peerConnection else { return }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            pc.add(candidate) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }
    }

    fileprivate func sendLocalCandidate(_ candidate: RTCIceCandidate) {
        guard !isTearingDown else { return }
        // Chain onto the single in-flight send task instead of spawning a fresh
        // untracked Task per candidate, so concurrency is bounded to one serial
        // chain teardown() can cancel — no candidate send outlives its connection.
        let previous = candidateSendTask
        candidateSendTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, !self.isTearingDown else { return }
            do {
                try await self.send(message: SignalMessage(type: "webrtc/candidate", value: candidate.sdp))
            } catch {
                log.warning("WebRTC failed to send candidate: \(describe(error), privacy: .public)")
            }
        }
    }

    fileprivate func attachVideoTrack(_ track: RTCVideoTrack, from pc: RTCPeerConnection) {
        guard pc === peerConnection, !isTearingDown else { return }
        if remoteVideoTrack === track { return }
        remoteVideoTrack?.remove(videoView)
        remoteVideoTrack = track
        track.add(videoView)
        // Do NOT yield .playing here — track-attach is not first frame. The UI
        // stays in .connecting until `handleVideoSizeChange` sees a real frame.
        log.info("WebRTC video track attached")
    }

    /// The video view reports its first non-zero size on the first decoded
    /// frame (and on later resolution changes). Latch so `.playing` is yielded
    /// exactly once per connection.
    fileprivate func handleVideoSizeChange(_ size: CGSize) {
        guard size.width > 0, size.height > 0, !firstFrameSeen else { return }
        firstFrameSeen = true
        stateContinuation.yield(.playing)
        log.info("WebRTC first frame rendered \(Int(size.width))x\(Int(size.height))")
    }

    /// Unified connection-state observer (ICE + DTLS). Surfaces a dead stream
    /// so the coordinator can reconnect / the UI can offer Retry.
    fileprivate func handleConnectionStateChange(_ state: RTCPeerConnectionState, from pc: RTCPeerConnection) {
        // Ignore callbacks from a superseded connection — `isTearingDown` is
        // reset by start() before queued @MainActor hops from the old
        // connection run, so identity-check the peer connection too.
        guard pc === peerConnection, !isTearingDown else { return }
        switch state {
        case .connected:
            // Recovery from a transient drop — frames resume on the still-attached track.
            disconnectGraceTask?.cancel()
            disconnectGraceTask = nil
            if firstFrameSeen { stateContinuation.yield(.playing) }
        case .disconnected:
            // Transient — give WebRTC a grace window to self-heal before failing.
            disconnectGraceTask?.cancel()
            disconnectGraceTask = Task { [weak self, pc] in
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, pc === self.peerConnection else { return }
                let live = self.peerConnection?.connectionState
                if live == .disconnected || live == .failed {
                    log.error("WebRTC connection lost (no recovery within grace window)")
                    self.stateContinuation.yield(.failed(reason: "WebRTC: connection lost"))
                    self.teardown()
                }
            }
        case .failed:
            disconnectGraceTask?.cancel()
            disconnectGraceTask = nil
            log.error("WebRTC connection failed")
            stateContinuation.yield(.failed(reason: "WebRTC: connection failed"))
            teardown()
        case .new, .connecting, .closed:
            break
        @unknown default:
            break
        }
    }

    private func send(message: SignalMessage) async throws {
        guard let socket else { throw WebRTCError.webSocketNotOpen }
        let data = try jsonEncoder.encode(message)
        guard let json = String(data: data, encoding: .utf8) else {
            throw WebRTCError.signalEncodingFailed
        }
        try await socket.send(.string(json))
        log.info("WebRTC -> \(message.type, privacy: .public)")
    }

    /// Replace the state channel so no event buffered from a prior connection
    /// survives into the next connection's bridge. Called at the top of every
    /// `start()` (after `teardown()` has cancelled the prior consumers).
    private func resetStateChannel() {
        stateContinuation.finish()
        var continuation: AsyncStream<StreamState>.Continuation!
        states = AsyncStream { continuation = $0 }
        stateContinuation = continuation
    }

    private func teardown() {
        isTearingDown = true
        connectTask?.cancel()
        connectTask = nil
        disconnectGraceTask?.cancel()
        disconnectGraceTask = nil
        candidateSendTask?.cancel()
        candidateSendTask = nil
        firstFrameSeen = false
        // Balance the one first-unmute activation with exactly one deactivation.
        if audioActivated {
            audioActivated = false
            audioQueue.async { AppAudioSessionConfigurator.setLiveAudioActive(false) }
        }
        receiveLoopTask?.cancel()
        receiveLoopTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        remoteVideoTrack?.remove(videoView)
        remoteVideoTrack = nil
        peerConnection?.close()
        peerConnection = nil
        pcDelegate?.player = nil
        pcDelegate = nil
    }

    /// Safety net for a player discarded without `stop()`/`teardown()` ever
    /// running (e.g. a credential save mid-stream drops the only reference). The
    /// first-unmute live-audio activation must still be balanced by exactly one
    /// deactivation or the audio session leaks active across the app.
    /// `teardown()` clears `audioActivated` after dispatching its own deactivate,
    /// so this fires only when teardown never ran — never doubling it.
    deinit {
        if audioActivated {
            audioQueue.async { AppAudioSessionConfigurator.setLiveAudioActive(false) }
        }
    }
}

// MARK: - Signaling message

private struct SignalMessage: Codable {
    let type: String
    let value: String
}

// MARK: - Peer connection delegate

private final class PeerConnectionDelegate: NSObject, RTCPeerConnectionDelegate {
    weak var player: WebRTCPlayer?

    func peerConnection(_ pc: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        Task { @MainActor [weak player] in
            player?.sendLocalCandidate(candidate)
        }
    }

    func peerConnection(_ pc: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams: [RTCMediaStream]) {
        guard let track = rtpReceiver.track as? RTCVideoTrack else { return }
        Task { @MainActor [weak player] in
            player?.attachVideoTrack(track, from: pc)
        }
    }

    // Unified ICE+DTLS connection state — drop detection lives here, not in the
    // legacy ICE-only `didChange RTCIceConnectionState` overload below.
    func peerConnection(_ pc: RTCPeerConnection, didChange newState: RTCPeerConnectionState) {
        Task { @MainActor [weak player] in
            player?.handleConnectionStateChange(newState, from: pc)
        }
    }

    // The rest of RTCPeerConnectionDelegate is required but unused here.
    func peerConnection(_ pc: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ pc: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ pc: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ pc: RTCPeerConnection) {}
    func peerConnection(_ pc: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ pc: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ pc: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ pc: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

// MARK: - Video view delegate (first-frame detection)

private final class VideoViewDelegate: NSObject, RTCVideoViewDelegate {
    weak var player: WebRTCPlayer?

    func videoView(_ videoView: RTCVideoRenderer, didChangeVideoSize size: CGSize) {
        Task { @MainActor [weak player] in
            player?.handleVideoSizeChange(size)
        }
    }
}

// MARK: - Errors

private enum WebRTCError: Error {
    case factoryReturnedNil
    case offerCreationReturnedNoSDP
    case webSocketNotOpen
    case signalEncodingFailed
}

private func describe(_ error: Error) -> String {
    if let webrtc = error as? WebRTCError {
        switch webrtc {
        case .factoryReturnedNil: return "peer-connection factory returned nil"
        case .offerCreationReturnedNoSDP: return "SDP creation returned nil"
        case .webSocketNotOpen: return "WebSocket isn't open"
        case .signalEncodingFailed: return "signaling JSON encoding failed"
        }
    }
    let ns = error as NSError
    return "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]"
}
