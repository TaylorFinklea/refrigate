import Foundation

// The seam between the Unified Timeline screens and the world. Screens render
// from these value types; previews use `MockTimelineDataSource`, and the live
// app uses an adapter over `FrigateClient` (see LiveTimelineDataSource). Async
// so the live adapter can fetch; the mock returns instantly.

protocol TimelineDataSource: Sendable {
    /// Whether the continuous-recording (Phase 6) layer is available. Drives the
    /// degraded vs. full scrubber across every screen.
    func capabilities() async throws -> ServerCapabilities
    /// Newest-first merged stream of events and no-footage gaps.
    func timeline() async throws -> [TimelineEntry]
    /// Cameras for the live-glance strip + gallery.
    func cameras() async throws -> [CameraStatus]
    /// The bottom filmstrip scrubber model for the Timeline screen.
    func scrubber() async throws -> TimeScrubberModel
}

/// Preview / offline data source carrying the exact mock content from the design
/// bundle (`Refrigate Signal.dc.html`).
struct MockTimelineDataSource: TimelineDataSource {
    var capabilitiesValue: ServerCapabilities = .full

    func capabilities() async throws -> ServerCapabilities { capabilitiesValue }
    func timeline() async throws -> [TimelineEntry] { MockTimelineData.entries }
    func cameras() async throws -> [CameraStatus] { MockTimelineData.cameras }
    func scrubber() async throws -> TimeScrubberModel {
        capabilitiesValue.hasRecordings ? MockTimelineData.timelineScrubber
                                        : MockTimelineData.degradedScrubber
    }
}

// MARK: - Mock content (exact values from the design)

enum MockTimelineData {
    /// Today at the given wall-clock time, in the current calendar — so the
    /// formatted labels read like the design ("1:52 PM") in the local locale.
    static func clock(_ hour: Int, _ minute: Int) -> Date {
        let cal = Calendar.current
        return cal.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    static let entries: [TimelineEntry] = [
        .event(TimelineEvent(id: "e1", detectionClass: .person, label: "Person", score: 0.87,
                             camera: "Front Door", zone: "Porch", start: clock(13, 52),
                             duration: 14, plate: nil, recognizedFace: nil, hasClip: true)),
        .event(TimelineEvent(id: "e2", detectionClass: .vehicle, label: "Car", score: 0.92,
                             camera: "Driveway", zone: "Drive", start: clock(13, 8),
                             duration: 42, plate: nil, recognizedFace: nil, hasClip: true)),
        .event(TimelineEvent(id: "e3", detectionClass: .person, label: "Person", score: 0.79,
                             camera: "Backyard", zone: "Lawn", start: clock(12, 41),
                             duration: 9, plate: nil, recognizedFace: nil, hasClip: true)),
        .gap(FootageGap(id: "g1", newer: clock(13, 5), older: clock(12, 40))),
        .event(TimelineEvent(id: "e4", detectionClass: .animal, label: "Dog", score: 0.84,
                             camera: "Backyard", zone: "Lawn", start: clock(12, 33),
                             duration: 21, plate: nil, recognizedFace: nil, hasClip: true)),
        .event(TimelineEvent(id: "e5", detectionClass: .vehicle, label: "Car", score: 0.95,
                             camera: "Driveway", zone: "Drive", start: clock(11, 58),
                             duration: 31, plate: "7XYZ123", recognizedFace: nil, hasClip: true)),
        .event(TimelineEvent(id: "e6", detectionClass: .person, label: "Taylor", score: 0.91,
                             camera: "Front Door", zone: "Porch", start: clock(11, 20),
                             duration: 12, plate: nil, recognizedFace: "Taylor", hasClip: true)),
    ]

    /// The event shown on the Event Detail mock — the recognized-face one so the
    /// FACE / FaceCheck cell is exercised (matches the design's detail screen).
    static var detailEvent: TimelineEvent {
        for case .event(let e) in entries where e.recognizedFace != nil { return e }
        for case .event(let e) in entries { return e }
        fatalError("no event in entries")
    }

    static let liveTileNames = ["Front Door", "Driveway", "Backyard", "Side Gate", "Patio"]

    static let cameras: [CameraStatus] = [
        CameraStatus(id: "front_door", displayName: "Front Door", isLive: true, isRecording: true,
                     isOnline: true, lastSeen: clock(13, 52), detectionText: "Person · 1:52",
                     detectionClass: .person),
        CameraStatus(id: "driveway", displayName: "Driveway", isLive: true, isRecording: true,
                     isOnline: true, lastSeen: clock(13, 8), detectionText: "Car · 1:08",
                     detectionClass: .vehicle),
        CameraStatus(id: "backyard", displayName: "Backyard", isLive: false, isRecording: true,
                     isOnline: true, lastSeen: clock(12, 33), detectionText: "Dog · 12:33",
                     detectionClass: .animal),
        CameraStatus(id: "garage", displayName: "Garage", isLive: false, isRecording: false,
                     isOnline: false, lastSeen: clock(9, 2),
                     detectionText: "No signal · last seen 9:02 AM", detectionClass: nil),
        CameraStatus(id: "side_gate", displayName: "Side Gate", isLive: true, isRecording: false,
                     isOnline: true, lastSeen: clock(10, 14), detectionText: "Person · 10:14",
                     detectionClass: .person),
        CameraStatus(id: "patio", displayName: "Patio", isLive: false, isRecording: true,
                     isOnline: true, lastSeen: nil, detectionText: "No recent events",
                     detectionClass: nil),
    ]

    /// Footage inputs for the zoomable bottom scrubber (recordings path).
    static let footageWindow: ClosedRange<Date> = clock(0, 0)...clock(14, 0)
    static let footageSpans: [FootageSegment] = [
        FootageSegment(start: clock(6, 0), end: clock(12, 40)),
        FootageSegment(start: clock(13, 5), end: clock(14, 0)),
    ]
    static var footageEvents: [TimelineEvent] {
        entries.compactMap { if case .event(let e) = $0 { e } else { nil } }
    }

    /// The bottom timeline filmstrip on the iPhone Timeline screen.
    static let timelineScrubber = TimeScrubberModel(
        cells: [
            .init(id: 0, weight: 3, isGap: false),
            .init(id: 1, weight: 3, isGap: false),
            .init(id: 2, weight: 1.4, isGap: true),
            .init(id: 3, weight: 3, isGap: false),
            .init(id: 4, weight: 3, isGap: false),
            .init(id: 5, weight: 2, isGap: false),
        ],
        ticks: [
            .init(id: 0, fraction: 0.30, detectionClass: .vehicle),
            .init(id: 1, fraction: 0.55, detectionClass: .animal),
            .init(id: 2, fraction: 0.62, detectionClass: .person),
            .init(id: 3, fraction: 0.78, detectionClass: .person),
        ],
        playheadFraction: 0.92,
        playheadIsLive: true,
        hourLabels: ["12 PM", "1 PM"],
        nowLabel: "NOW"
    )

    /// The scrubber on the Scrubber/player screen (past playback, amber knob).
    static let playerScrubber = TimeScrubberModel(
        cells: [
            .init(id: 0, weight: 3, isGap: false),
            .init(id: 1, weight: 3, isGap: false),
            .init(id: 2, weight: 1.4, isGap: true),
            .init(id: 3, weight: 3, isGap: false),
            .init(id: 4, weight: 3, isGap: false),
        ],
        ticks: [
            .init(id: 0, fraction: 0.30, detectionClass: .vehicle),
            .init(id: 1, fraction: 0.62, detectionClass: .person),
            .init(id: 2, fraction: 0.78, detectionClass: .animal),
        ],
        playheadFraction: 0.70,
        playheadIsLive: false,
        hourLabels: ["12 PM", "1 PM", "2 PM"],
        nowLabel: nil
    )

    /// The large viewer scrubber on iPad / macOS.
    static let viewerScrubber = TimeScrubberModel(
        cells: [
            .init(id: 0, weight: 4, isGap: false),
            .init(id: 1, weight: 4, isGap: false),
            .init(id: 2, weight: 4, isGap: false),
            .init(id: 3, weight: 1.4, isGap: true),
            .init(id: 4, weight: 4, isGap: false),
            .init(id: 5, weight: 4, isGap: false),
            .init(id: 6, weight: 3, isGap: false),
        ],
        ticks: [
            .init(id: 0, fraction: 0.20, detectionClass: .person),
            .init(id: 1, fraction: 0.44, detectionClass: .vehicle),
            .init(id: 2, fraction: 0.67, detectionClass: .animal),
            .init(id: 3, fraction: 0.75, detectionClass: .person),
        ],
        playheadFraction: 0.92,
        playheadIsLive: true,
        hourLabels: ["10 AM", "11 AM", "12 PM", "1 PM"],
        nowLabel: "NOW · 2 PM"
    )

    /// Degraded (events-only) scrubber: ticks only, no footage, no playhead.
    static let degradedScrubber = TimeScrubberModel(
        cells: [],
        ticks: [
            .init(id: 0, fraction: 0.30, detectionClass: .vehicle),
            .init(id: 1, fraction: 0.55, detectionClass: .animal),
            .init(id: 2, fraction: 0.62, detectionClass: .person),
            .init(id: 3, fraction: 0.78, detectionClass: .person),
        ],
        playheadFraction: 0,
        playheadIsLive: false,
        hourLabels: [],
        nowLabel: nil
    )
}
