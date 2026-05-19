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
                self?.stateContinuation.yield(.failed(reason: "WebRTC: \(describe(error))"))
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
            throw WebRTCError.factoryReturnedNil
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
                cont.resume(throwing: WebRTCError.offerCreationReturnedNoSDP)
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
        // URLSession.shared shares HTTPCookieStorage so the frigate_token cookie
        // is included automatically. We also belt-and-suspender the header in
        // case the session was constructed without shared storage.
        if let cookies = HTTPCookieStorage.shared.cookies(for: offerURL), !cookies.isEmpty {
            let header = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            request.setValue(header, forHTTPHeaderField: "Cookie")
        }
        request.httpBody = offer.sdp.data(using: .utf8)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw WebRTCError.offerPostFailed(urlError: error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw WebRTCError.nonHTTPResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            let bodyExcerpt = String(data: data, encoding: .utf8).map { String($0.prefix(200)) }
            throw WebRTCError.offerPostStatus(code: http.statusCode, body: bodyExcerpt)
        }
        guard let answerSDP = String(data: data, encoding: .utf8) else {
            throw WebRTCError.answerNotUTF8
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

        stateContinuation.yield(.failed(reason: "WebRTC: answer contained no video track"))
    }
}

private enum WebRTCError: Error {
    case factoryReturnedNil
    case offerCreationReturnedNoSDP
    case offerPostFailed(urlError: URLError)
    case nonHTTPResponse
    case offerPostStatus(code: Int, body: String?)
    case answerNotUTF8
}

private func describe(_ error: Error) -> String {
    if let webrtc = error as? WebRTCError {
        switch webrtc {
        case .factoryReturnedNil:
            return "peer-connection factory returned nil"
        case .offerCreationReturnedNoSDP:
            return "createOffer returned no SDP"
        case .offerPostFailed(let urlError):
            return "offer POST transport failed: \(urlError.localizedDescription) [code \(urlError.code.rawValue)]"
        case .nonHTTPResponse:
            return "offer POST returned non-HTTP response"
        case .offerPostStatus(let code, let body):
            return "offer POST returned HTTP \(code)\(body.map { ": \($0)" } ?? "")"
        case .answerNotUTF8:
            return "answer SDP was not UTF-8"
        }
    }
    let ns = error as NSError
    return "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]"
}
