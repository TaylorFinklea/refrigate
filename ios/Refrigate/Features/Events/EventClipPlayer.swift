import AVFoundation
import Foundation
import OSLog

private let log = Logger(subsystem: "app.refrigate", category: "Clip")

/// Loads and plays an event clip MP4.
///
/// Frigate's `/api/events/<id>/clip.mp4` endpoint doesn't serve the file in a
/// way AVPlayer can progressively stream — AVPlayer's range-request negotiation
/// fails with NSOSStatusErrorDomain -12939 ("Operation Stopped"). So instead of
/// streaming, the whole clip is downloaded to a temp file (URLSession.shared
/// carries the frigate_token cookie automatically) and played from disk, which
/// has no range-request negotiation at all.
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

    private var downloadTask: Task<Void, Never>?
    private var tempFileURL: URL?

    init(clipURL: URL) {
        downloadTask = Task { [weak self] in
            await self?.download(clipURL)
        }
    }

    func stop() {
        downloadTask?.cancel()
        player?.pause()
        if let tempFileURL {
            try? FileManager.default.removeItem(at: tempFileURL)
        }
    }

    private func download(_ clipURL: URL) async {
        let cookieCount = HTTPCookieStorage.shared.cookies(for: clipURL)?.count ?? 0
        log.info("Clip download url=\(clipURL.absoluteString, privacy: .public) cookies=\(cookieCount)")

        do {
            let request = URLRequest(url: clipURL, timeoutInterval: 30)
            // URLSession.shared shares HTTPCookieStorage, so the frigate_token
            // cookie is attached to the download automatically.
            let (downloadedURL, response) = try await URLSession.shared.download(for: request)

            guard let http = response as? HTTPURLResponse else {
                state = .failed("clip response was not HTTP")
                return
            }
            guard (200..<300).contains(http.statusCode) else {
                state = .failed("clip download returned HTTP \(http.statusCode)")
                log.error("Clip download HTTP \(http.statusCode)")
                return
            }

            // download(for:) returns a temp file the system deletes when this
            // call returns — move it somewhere stable for the player's lifetime.
            let stableURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension("mp4")
            try FileManager.default.moveItem(at: downloadedURL, to: stableURL)
            tempFileURL = stableURL

            if Task.isCancelled {
                try? FileManager.default.removeItem(at: stableURL)
                return
            }

            let player = AVPlayer(url: stableURL)
            self.player = player
            state = .playing
            player.play()
            log.info("Clip playing from local file")
        } catch is CancellationError {
            // View dismissed mid-download; nothing to surface.
        } catch {
            let ns = error as NSError
            state = .failed("\(ns.localizedDescription) [\(ns.domain) \(ns.code)]")
            log.error("Clip download failed: \(ns.localizedDescription, privacy: .public) [\(ns.domain) \(ns.code)]")
        }
    }
}
