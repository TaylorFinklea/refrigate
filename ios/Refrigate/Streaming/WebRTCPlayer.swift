import Foundation
import UIKit
@preconcurrency import WebRTC

@MainActor
final class WebRTCPlayer: NSObject, StreamPlayer {
    let offerURL: URL
    let session: HTTPSession
    let view: UIView

    private let factory: RTCPeerConnectionFactory
    private var peerConnection: RTCPeerConnection?
    private let videoView: RTCMTLVideoView
    private var remoteVideoTrack: RTCVideoTrack?
    private let stateContinuation: AsyncStream<StreamState>.Continuation
    let states: AsyncStream<StreamState>

    init(offerURL: URL, session: HTTPSession) {
        self.offerURL = offerURL
        self.session = session

        RTCInitializeSSL()
        let videoEncoder = RTCDefaultVideoEncoderFactory()
        let videoDecoder = RTCDefaultVideoDecoderFactory()
        self.factory = RTCPeerConnectionFactory(encoderFactory: videoEncoder, decoderFactory: videoDecoder)

        let mtl = RTCMTLVideoView()
        mtl.videoContentMode = .scaleAspectFit
        self.videoView = mtl
        self.view = mtl

        var continuation: AsyncStream<StreamState>.Continuation!
        self.states = AsyncStream { continuation = $0 }
        self.stateContinuation = continuation
        super.init()
    }

    deinit {
        RTCCleanupSSL()
    }

    func start() {
        stateContinuation.yield(.connecting)
        Task { [weak self] in
            do {
                try await self?.connect()
            } catch {
                self?.stateContinuation.yield(.failed(reason: error.localizedDescription))
            }
        }
    }

    func stop() {
        peerConnection?.close()
        peerConnection = nil
        remoteVideoTrack?.remove(videoView)
        remoteVideoTrack = nil
        stateContinuation.yield(.idle)
    }

    func setMuted(_ muted: Bool) {
        guard let connection = peerConnection else { return }
        for transceiver in connection.transceivers where transceiver.mediaType == .audio {
            transceiver.receiver.track?.isEnabled = !muted
        }
    }

    private func connect() async throws {
        let config = RTCConfiguration()
        config.iceServers = [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        config.sdpSemantics = .unifiedPlan

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let connection = factory.peerConnection(with: config, constraints: constraints, delegate: nil) else {
            throw FrigateError.http(status: -1, body: "peer connection init failed")
        }

        let videoInit = RTCRtpTransceiverInit()
        videoInit.direction = .recvOnly
        connection.addTransceiver(of: .video, init: videoInit)

        let audioInit = RTCRtpTransceiverInit()
        audioInit.direction = .recvOnly
        connection.addTransceiver(of: .audio, init: audioInit)

        let offerConstraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        let offer = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<RTCSessionDescription, Error>) in
            connection.offer(for: offerConstraints) { sdp, error in
                if let error { cont.resume(throwing: error); return }
                if let sdp { cont.resume(returning: sdp); return }
                cont.resume(throwing: FrigateError.http(status: -1, body: "no offer"))
            }
        }

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.setLocalDescription(offer) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }

        var request = URLRequest(url: offerURL, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/sdp", forHTTPHeaderField: "Content-Type")
        request.setValue("application/sdp", forHTTPHeaderField: "Accept")
        request.httpBody = offer.sdp.data(using: .utf8)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: String(data: data, encoding: .utf8))
        }
        guard let answerSDP = String(data: data, encoding: .utf8) else {
            throw FrigateError.decoding("answer not utf8")
        }

        let answer = RTCSessionDescription(type: .answer, sdp: answerSDP)
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            connection.setRemoteDescription(answer) { error in
                if let error { cont.resume(throwing: error) } else { cont.resume(returning: ()) }
            }
        }

        self.peerConnection = connection

        for transceiver in connection.transceivers where transceiver.mediaType == .video {
            if let videoTrack = transceiver.receiver.track as? RTCVideoTrack {
                videoTrack.add(videoView)
                self.remoteVideoTrack = videoTrack
                stateContinuation.yield(.playing)
                return
            }
        }

        stateContinuation.yield(.failed(reason: "no video track in answer"))
    }
}
