import AVFoundation
import Foundation
import ImageIO
import Observation
import OSLog
import UIKit

private let timelinePreviewLog = Logger(subsystem: "dev.finklea.refrigate", category: "TimelinePreview")

@MainActor
struct TimelinePreviewFormatPreferenceStore {
    var userDefaults: UserDefaults = .standard
    var key: String = "timelinePreviewFormat"

    var preferred: TimelinePreviewFormat? {
        get {
            guard let rawValue = userDefaults.string(forKey: key) else { return nil }
            return TimelinePreviewFormat(rawValue: rawValue)
        }
        nonmutating set {
            if let newValue {
                userDefaults.set(newValue.rawValue, forKey: key)
            } else {
                userDefaults.removeObject(forKey: key)
            }
        }
    }
}

@MainActor
@Observable
final class TimelinePreviewPlayer {
    enum State: Equatable {
        case idle
        case loading
        case playing(TimelinePreviewFormat)
        case unavailable
        case failed(String)
    }

    private(set) var state: State = .idle
    private(set) var player: AVPlayer?
    private(set) var animatedImage: UIImage?

    private let camera: String
    private let client: FrigateClient
    private var preferences: TimelinePreviewFormatPreferenceStore
    private var workTask: Task<Void, Never>?
    private var tempFiles: [URL] = []
    private var lastRange: TimelinePreviewRange?

    init(
        camera: String,
        client: FrigateClient,
        preferences: TimelinePreviewFormatPreferenceStore = TimelinePreviewFormatPreferenceStore()
    ) {
        self.camera = camera
        self.client = client
        self.preferences = preferences
    }

    func load(range: TimelinePreviewRange) {
        lastRange = range
        workTask?.cancel()
        clearMedia()

        guard range.end.timeIntervalSince(range.start) > 0 else {
            state = .unavailable
            return
        }

        state = .loading
        workTask = Task { [weak self] in
            await self?.loadPreview(range: range)
        }
    }

    func retry() {
        guard let lastRange else { return }
        load(range: lastRange)
    }

    func stop() {
        workTask?.cancel()
        workTask = nil
        clearMedia()
        state = .idle
    }

    private func loadPreview(range: TimelinePreviewRange) async {
        let probe = TimelinePreviewFormatProbe(preferred: preferences.preferred)
        var errors: [Error] = []

        for format in probe.attempts {
            do {
                try Task.checkCancellation()
                let data = try await client.cameraPreviewData(
                    camera: camera,
                    start: range.start,
                    end: range.end,
                    format: format
                )
                try Task.checkCancellation()
                switch format {
                case .mp4:
                    try await applyMP4(data)
                case .gif:
                    try applyGIF(data)
                }
                preferences.preferred = format
                state = .playing(format)
                timelinePreviewLog.info("Timeline preview loaded format=\(format.rawValue, privacy: .public)")
                return
            } catch is CancellationError {
                return
            } catch {
                errors.append(error)
                timelinePreviewLog.error("Timeline preview failed format=\(format.rawValue, privacy: .public): \(String(describing: error), privacy: .public)")
            }
        }

        preferences.preferred = nil
        clearMedia()
        if errors.allSatisfy(Self.isUnavailableError) {
            state = .unavailable
        } else {
            state = .failed("Couldn't load preview.")
        }
    }

    private func applyMP4(_ data: Data) async throws {
        let url = makeTempURL(extension: "mp4")
        tempFiles.append(url)
        try data.write(to: url, options: .atomic)
        let asset = AVURLAsset(url: url)
        _ = try await asset.load(.duration)
        let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        self.player = player
        self.animatedImage = nil
        player.play()
    }

    private func applyGIF(_ data: Data) throws {
        guard let image = AnimatedGIFDecoder.decode(data: data) else {
            throw TimelinePreviewPlayerError.invalidGIF
        }
        player?.pause()
        player = nil
        animatedImage = image
    }

    private func clearMedia() {
        player?.pause()
        player = nil
        animatedImage = nil
        for url in tempFiles {
            try? FileManager.default.removeItem(at: url)
        }
        tempFiles.removeAll()
    }

    private func makeTempURL(extension pathExtension: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(pathExtension)
    }

    private static func isUnavailableError(_ error: Error) -> Bool {
        if case FrigateError.notFound = error { return true }
        return false
    }
}

private enum TimelinePreviewPlayerError: Error {
    case invalidGIF
}

enum AnimatedGIFDecoder {
    static func decode(data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let frameCount = CGImageSourceGetCount(source)
        guard frameCount > 0 else { return nil }

        var frames: [UIImage] = []
        var duration: TimeInterval = 0
        for index in 0..<frameCount {
            guard let image = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: image))
            duration += frameDuration(at: index, source: source)
        }

        guard !frames.isEmpty else { return nil }
        return UIImage.animatedImage(with: frames, duration: max(duration, 0.1 * Double(frames.count)))
    }

    private static func frameDuration(at index: Int, source: CGImageSource) -> TimeInterval {
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
            let gif = properties[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        else {
            return 0.1
        }

        let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? TimeInterval
        let clamped = gif[kCGImagePropertyGIFDelayTime] as? TimeInterval
        let duration = unclamped ?? clamped ?? 0.1
        return duration < 0.02 ? 0.1 : duration
    }
}
