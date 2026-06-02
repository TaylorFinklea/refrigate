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
    private var socket: URLSessionWebSocketTask?
    private var receiveLoopTask: Task<Void, Never>?
    private var pcDelegate: PeerConnectionDelegate?

    private let stateContinuation: AsyncStream<StreamState>.Continuation
    let states: AsyncStream<StreamState>

    init(signalingURL: URL) {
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
        mtl.videoContentMode = .scaleAspectFit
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
    }

    private static let sslInitOnce: Void = {
        RTCInitializeSSL()
    }()

    func start() {
        stateContinuation.yield(.connecting)
        log.info("WebRTC.start url=\(self.signalingURL.absoluteString, privacy: .public)")
        Task { [weak self] in
            do {
                try await self?.connect()
                log.info("WebRTC.connect succeeded")
            } catch {
                let reason = describe(error)
                log.error("WebRTC.connect failed: \(reason, privacy: .public)")
                self?.stateContinuation.yield(.failed(reason: "WebRTC: \(reason)"))
                self?.teardown()
            }
        }
    }

    func stop() {
        teardown()
        stateContinuation.yield(.idle)
    }

    func setMuted(_ muted: Bool) {
        guard let connection = peerConnection else { return }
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
                    let reason = describe(error)
                    log.error("WebSocket receive failed: \(reason, privacy: .public)")
                    self.stateContinuation.yield(.failed(reason: "WebRTC: signaling channel closed: \(reason)"))
                    // Tear down so the peer connection, video track, and
                    // socket don't leak when the channel closes — the
                    // coordinator may swap players but the failed player
                    // would otherwise hold its resources until process exit.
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
            decoded = try JSONDecoder().decode(SignalMessage.self, from: data)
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
        Task { [weak self] in
            do {
                try await self?.send(message: SignalMessage(type: "webrtc/candidate", value: candidate.sdp))
            } catch {
                log.warning("WebRTC failed to send candidate: \(describe(error), privacy: .public)")
            }
        }
    }

    fileprivate func attachVideoTrack(_ track: RTCVideoTrack) {
        if remoteVideoTrack === track { return }
        remoteVideoTrack?.remove(videoView)
        remoteVideoTrack = track
        track.add(videoView)
        stateContinuation.yield(.playing)
        log.info("WebRTC video track attached")
    }

    private func send(message: SignalMessage) async throws {
        guard let socket else { throw WebRTCError.webSocketNotOpen }
        let data = try JSONEncoder().encode(message)
        guard let json = String(data: data, encoding: .utf8) else {
            throw WebRTCError.signalEncodingFailed
        }
        try await socket.send(.string(json))
        log.info("WebRTC -> \(message.type, privacy: .public)")
    }

    private func teardown() {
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
            player?.attachVideoTrack(track)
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
