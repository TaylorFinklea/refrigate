import AVFoundation
import Foundation
import OSLog

private let log = Logger(subsystem: "dev.finklea.refrigate", category: "Clip")

/// Loads and plays an event clip.
///
/// Two Frigate quirks shape this:
///  1. `/api/events/<id>/clip.mp4` won't progressively stream — AVPlayer's
///     range-request negotiation fails (NSOSStatusErrorDomain -12939). So the
///     whole clip is downloaded first (URLSession.shared carries the
///     frigate_token cookie automatically).
///  2. Frigate muxes the clip as a *fragmented* MP4 (moof/mdat fragments).
///     AVFoundation parses fragmented MP4 but its playback pipeline rejects a
///     standalone fragmented file (-11800/-12746). So the downloaded clip is
///     re-muxed into a plain MP4 via a passthrough export (sample copy, no
///     re-encode) before playback.
@MainActor
@Observable
final class ClipPlayer {
    enum State: Equatable {
        case loading
        case playing
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var player: AVPlayer?

    private var workTask: Task<Void, Never>?
    private var statusObservation: NSKeyValueObservation?
    private var tempFiles: [URL] = []

    init(clipURL: URL) {
        workTask = Task { [weak self] in
            await self?.load(clipURL)
        }
    }

    func stop() {
        workTask?.cancel()
        statusObservation?.invalidate()
        statusObservation = nil
        player?.pause()
        for url in tempFiles {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func load(_ clipURL: URL) async {
        do {
            let fragmented = try await download(clipURL)
            if Task.isCancelled { return }
            let standard = try await remuxToStandardMP4(fragmented)
            // The fragmented original is no longer needed once re-muxed.
            try? FileManager.default.removeItem(at: fragmented)
            tempFiles.removeAll { $0 == fragmented }
            if Task.isCancelled { return }
            startPlayback(of: standard)
        } catch is CancellationError {
            // View dismissed mid-load; nothing to surface.
        } catch {
            fail(describeClipError(error))
        }
    }

    /// Downloads the clip to a temp file. Throws on a non-2xx response.
    private func download(_ clipURL: URL) async throws -> URL {
        let cookieCount = HTTPCookieStorage.shared.cookies(for: clipURL)?.count ?? 0
        log.info("Clip download url=\(clipURL.absoluteString, privacy: .public) cookies=\(cookieCount)")

        let request = URLRequest(url: clipURL, timeoutInterval: 30)
        let (downloadedURL, response) = try await URLSession.shared.download(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw ClipError.message("clip response was not HTTP")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ClipError.message("clip download returned HTTP \(http.statusCode)")
        }

        let fragmented = makeTempURL()
        try FileManager.default.moveItem(at: downloadedURL, to: fragmented)
        tempFiles.append(fragmented)

        let size = (try? FileManager.default.attributesOfItem(atPath: fragmented.path)[.size] as? Int) ?? -1
        log.info("Clip downloaded status=\(http.statusCode) bytes=\(size)")
        return fragmented
    }

    /// Re-muxes a (possibly fragmented) MP4 into a plain MP4 via a passthrough
    /// export — copies the compressed samples, no transcode, fast.
    private func remuxToStandardMP4(_ source: URL) async throws -> URL {
        let asset = AVURLAsset(url: source)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw ClipError.message("couldn't create export session")
        }
        let output = makeTempURL()
        tempFiles.append(output)
        log.info("Clip remux started")
        try await export.export(to: output, as: .mp4)
        log.info("Clip remux done")
        return output
    }

    private func startPlayback(of url: URL) {
        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        self.player = player

        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor in
                guard let self else { return }
                switch item.status {
                case .readyToPlay:
                    self.state = .playing
                    self.player?.play()
                    log.info("Clip ready, playing")
                case .failed:
                    let reason = describeClipError(item.error)
                    self.state = .failed(reason)
                    log.error("Clip playback failed: \(reason, privacy: .public)")
                default:
                    break
                }
            }
        }
    }

    private func makeTempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")
    }

    private func fail(_ reason: String) {
        state = .failed(reason)
        log.error("Clip failed: \(reason, privacy: .public)")
    }
}

private enum ClipError: Error {
    case message(String)
}

private func describeClipError(_ error: Error?) -> String {
    guard let error else { return "unknown playback error" }
    if case ClipError.message(let message) = error {
        return message
    }
    let ns = error as NSError
    if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError {
        return "\(ns.localizedDescription) [\(ns.domain) \(ns.code)] / [\(underlying.domain) \(underlying.code)]"
    }
    return "\(ns.localizedDescription) [\(ns.domain) \(ns.code)]"
}
