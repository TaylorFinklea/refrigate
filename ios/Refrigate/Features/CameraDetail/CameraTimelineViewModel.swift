import Foundation
import Observation

@MainActor
@Observable
final class CameraTimelineViewModel {
    enum MetadataPhase: Equatable {
        case idle
        case loading
        case loaded
        case unavailable
        case failed(String)
    }

    let camera: Camera
    private let calendar: Calendar
    private let planner: TimelinePreviewRangePlanner
    private var metadataTask: Task<Void, Never>?

    var scope: TimelineDayScope
    var playhead: Date
    var previewClips: [TimelinePreviewClip] = []
    var metadataPhase: MetadataPhase = .idle

    init(
        camera: Camera,
        now: Date = .now,
        calendar: Calendar = .current,
        planner: TimelinePreviewRangePlanner = TimelinePreviewRangePlanner(maxDuration: 60)
    ) {
        self.camera = camera
        self.calendar = calendar
        self.planner = planner
        let scope = TimelineDayScope(containing: now, calendar: calendar)
        self.scope = scope
        self.playhead = scope.initialPlayhead(near: now)
    }

    func loadMetadata(client: FrigateClient) {
        metadataTask?.cancel()
        metadataPhase = .loading
        let cameraName = camera.name
        let scope = scope
        metadataTask = Task { [weak self] in
            do {
                let clips = try await client.previewClips(camera: cameraName, start: scope.start, end: scope.end)
                try Task.checkCancellation()
                self?.previewClips = clips
                self?.metadataPhase = .loaded
            } catch is CancellationError {
                return
            } catch FrigateError.notFound {
                self?.previewClips = []
                self?.metadataPhase = .unavailable
            } catch {
                self?.previewClips = []
                self?.metadataPhase = .failed("Couldn't load motion previews.")
            }
        }
    }

    func stop() {
        metadataTask?.cancel()
        metadataTask = nil
    }

    func moveDay(by days: Int, client: FrigateClient, previewPlayer: TimelinePreviewPlayer) {
        scope = scope.advanced(by: days, calendar: calendar)
        playhead = scope.initialPlayhead(near: .now)
        loadMetadata(client: client)
        loadInitialPreview(previewPlayer)
    }

    func loadInitialPreview(_ previewPlayer: TimelinePreviewPlayer) {
        let start = max(scope.start, playhead.addingTimeInterval(-planner.maxDuration))
        previewPlayer.load(range: TimelinePreviewRange(start: start, end: playhead, isCapped: false))
    }

    func jump(to date: Date, previewPlayer: TimelinePreviewPlayer) {
        let destination = scope.clamp(date)
        let range = planner.range(from: playhead, to: destination)
        playhead = destination
        previewPlayer.load(range: range)
    }

    func jump(toFraction fraction: Double, previewPlayer: TimelinePreviewPlayer) {
        jump(to: scope.date(at: fraction), previewPlayer: previewPlayer)
    }
}
