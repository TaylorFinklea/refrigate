import Testing
import Foundation
@testable import Refrigate

// File-scope (non-isolated) fixtures so the @Sendable mock responder can read them
// without crossing the suite's @MainActor isolation.
private let timelineConfigJSON = """
{"version":"0.14.0","cameras":{
  "front_door":{"enabled":true,"name":"front_door","objects":{"track":["person","car"]},"audio":{"enabled":false}},
  "backyard":{"enabled":true,"name":"backyard","objects":{"track":["person"]},"audio":{"enabled":true}}
},"auth":{"enabled":false}}
"""

private let timelineTwoEventsJSON = """
[
  {"id":"e-person","camera":"front_door","label":"person","sub_label":"delivery","start_time":1715900000.0,"end_time":1715900008.0,"score":0.85,"has_clip":true,"has_snapshot":true,"zones":["yard"]},
  {"id":"e-dog","camera":"backyard","label":"dog","sub_label":null,"start_time":1715900100.0,"end_time":null,"score":0.62,"has_clip":false,"has_snapshot":true,"zones":[]}
]
"""

private func timelineRecentRecordingsJSON() -> String {
    let now = Date().timeIntervalSince1970
    return "[{\"id\":1,\"start_time\":\(now - 600),\"end_time\":\(now - 10),\"duration\":590}]"
}

/// Characterization tests for `TimelineViewModel` — the most stateful, branch-heavy
/// code in the app and previously untested (bug-bash arch finding). Covers the pure
/// mappers directly and the `load()` / `delete()` / `event(byID:)` / `scrubDestination`
/// flows via a routing `MockHTTPSession`.
@MainActor
@Suite struct TimelineViewModelTests {
    private static let baseURL = URL(string: "https://frigate.local")!

    private func decodeEvent(_ json: String) throws -> FrigateEvent {
        try JSONDecoder().decode(FrigateEvent.self, from: Data(json.utf8))
    }

    private func makeVM(_ responder: @escaping MockHTTPSession.Responder) -> TimelineViewModel {
        let session = MockHTTPSession(responder: responder)
        let http = FrigateHTTPClient(baseURL: Self.baseURL, session: session)
        return TimelineViewModel(
            interceptor: ReloginInterceptor(http: http, credential: { nil }),
            client: FrigateClient(http: http),
            thumbnails: ThumbnailService(session: session, baseURL: Self.baseURL)
        )
    }

    /// Routes load()'s requests by path/method; recordings default to empty.
    private func router(events: String? = nil, recordings: String = "[]",
                        eventByID: String? = nil, deleteStatus: Int = 200) -> MockHTTPSession.Responder {
        let eventsBody = events ?? timelineTwoEventsJSON
        return { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"
            func resp(_ code: Int, _ body: String) -> (Data, HTTPURLResponse) {
                (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: "HTTP/2", headerFields: nil)!)
            }
            if method == "DELETE" { return resp(deleteStatus, "{}") }
            if path == "/api/events" { return resp(200, eventsBody) }
            if path == "/api/config" { return resp(200, timelineConfigJSON) }
            if path.hasSuffix("/recordings") { return resp(200, recordings) }
            if path.hasPrefix("/api/events/"), let body = eventByID { return resp(200, body) }
            return resp(200, "[]")
        }
    }

    private func event(id: String) -> TimelineEvent {
        TimelineEvent(id: id, detectionClass: .person, label: "P", score: 0.9, camera: "C", zone: "Z",
                      start: Date(timeIntervalSince1970: 1000), duration: 0, plate: nil, recognizedFace: nil, hasClip: false)
    }

    // MARK: - timelineEvent mapping

    @Test func mapsPersonSubLabelToRecognizedFace() throws {
        let mapped = TimelineViewModel.timelineEvent(from: try decodeEvent("""
        {"id":"x","camera":"front_door","label":"person","sub_label":"Jane","start_time":100,"end_time":110,"score":0.9,"has_clip":true,"has_snapshot":true,"zones":["yard"]}
        """))
        #expect(mapped.detectionClass == .person)
        #expect(mapped.recognizedFace == "Jane")
        #expect(mapped.plate == nil)
        #expect(mapped.label == "Jane")
        #expect(mapped.zone == "Yard")
        #expect(mapped.hasClip)
        #expect(mapped.duration == 10)
    }

    @Test func mapsVehicleSubLabelToPlate() throws {
        let mapped = TimelineViewModel.timelineEvent(from: try decodeEvent("""
        {"id":"x","camera":"drive","label":"car","sub_label":"ABC123","start_time":100,"end_time":105,"score":0.8,"has_clip":false,"has_snapshot":true,"zones":[]}
        """))
        #expect(mapped.detectionClass == .vehicle)
        #expect(mapped.plate == "ABC123")
        #expect(mapped.recognizedFace == nil)
        #expect(mapped.label == "Car")
        #expect(mapped.zone == "—")
    }

    @Test func mapsPlainEventUsesCapitalizedLabelAndNowDuration() throws {
        let mapped = TimelineViewModel.timelineEvent(from: try decodeEvent("""
        {"id":"x","camera":"yard","label":"dog","sub_label":null,"start_time":100,"end_time":null,"score":0.6,"has_clip":false,"has_snapshot":true,"zones":[]}
        """))
        #expect(mapped.detectionClass == .animal)
        #expect(mapped.label == "Dog")
        #expect(mapped.plate == nil)
        #expect(mapped.recognizedFace == nil)
        #expect(mapped.duration >= 0)  // open event: end defaults to now
    }

    // MARK: - cameraStatuses

    @Test func cameraStatusesReflectEnabledRecordingAndLatestEvent() {
        let front = Camera(name: "front_door", enabled: true, trackedObjects: [], hasAudio: false)
        let gate = Camera(name: "side_gate", enabled: false, trackedObjects: [], hasAudio: false)
        let event = TimelineEvent(id: "e", detectionClass: .person, label: "Person", score: 0.9,
                                  camera: front.displayName, zone: "Yard", start: Date(timeIntervalSince1970: 1000),
                                  duration: 5, plate: nil, recognizedFace: nil, hasClip: true)

        let statuses = TimelineViewModel.cameraStatuses(cameras: [front, gate], events: [event], recording: true)

        let frontStatus = statuses.first { $0.id == "front_door" }
        #expect(frontStatus?.isLive == true)
        #expect(frontStatus?.isRecording == true)        // recording && enabled
        #expect(frontStatus?.isOnline == true)
        #expect(frontStatus?.detectionText.contains("Person") == true)
        #expect(frontStatus?.detectionClass == .person)

        let gateStatus = statuses.first { $0.id == "side_gate" }
        #expect(gateStatus?.isLive == false)             // disabled
        #expect(gateStatus?.isRecording == false)        // recording flag but not enabled
        #expect(gateStatus?.detectionText == "No recent events")
    }

    // MARK: - degradedScrubber

    @Test func degradedScrubberCapsTicksAtTwelveAndHasNoCells() {
        let events = (0..<20).map { i in
            TimelineEvent(id: "e\(i)", detectionClass: .person, label: "P", score: 0.9, camera: "C", zone: "Z",
                          start: Date(timeIntervalSince1970: Double(i) * 60), duration: 5,
                          plate: nil, recognizedFace: nil, hasClip: false)
        }
        let model = TimelineViewModel.degradedScrubber(from: events)
        #expect(model.ticks.count == 12)
        #expect(model.cells.isEmpty)
    }

    // MARK: - load()

    @Test func loadPopulatesEntriesAndCamerasWithoutRecordings() async {
        let vm = makeVM(router())
        await vm.load()
        #expect(vm.state == .loaded)
        #expect(vm.entries.count == 2)
        #expect(vm.cameras.count == 2)
        #expect(vm.capabilities.hasRecordings == false)
        #expect(vm.footageWindow == nil)
        #expect(vm.footageSpans.isEmpty)
    }

    @Test func loadDetectsRecordingsAndPopulatesFootage() async {
        let vm = makeVM(router(recordings: timelineRecentRecordingsJSON()))
        await vm.load()
        #expect(vm.capabilities.hasRecordings == true)
        #expect(!vm.footageSpans.isEmpty)
        #expect(vm.footageWindow != nil)
        // Cameras are sorted by key (backyard < front_door), so the first probe is
        // backyard; the router returns footage for it, backing the scrubber.
        let dest = vm.scrubDestination(at: Date())
        #expect(dest?.cameraID == "backyard")
    }

    @Test func loadWithEmptyEventsLoadsEmptyFeed() async {
        let vm = makeVM(router(events: "[]"))
        await vm.load()
        #expect(vm.state == .loaded)
        #expect(vm.entries.isEmpty)
        #expect(vm.capabilities.hasRecordings == false)
    }

    @Test func loadFailsWhenServerErrorsAndNoCachedEntries() async {
        let vm = makeVM { request in
            (Data("err".utf8), HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: "HTTP/2", headerFields: nil)!)
        }
        await vm.load()
        if case .failed = vm.state {} else { Issue.record("expected .failed, got \(vm.state)") }
        #expect(vm.entries.isEmpty)
    }

    @Test func scrubDestinationIsNilWithoutRecordings() async {
        let vm = makeVM(router())
        await vm.load()
        #expect(vm.scrubDestination(at: Date()) == nil)
    }

    // MARK: - delete()

    @Test func deleteRemovesEventAndReturnsTrue() async {
        let vm = makeVM(router())
        await vm.load()
        #expect(vm.entries.count == 2)
        let ok = await vm.delete(event(id: "e-person"))
        #expect(ok)
        #expect(vm.entries.count == 1)
    }

    @Test func deleteTreatsNotFoundAsSuccess() async {
        let vm = makeVM(router(deleteStatus: 404))
        await vm.load()
        let ok = await vm.delete(event(id: "e-person"))
        #expect(ok)
        #expect(vm.entries.count == 1)
    }

    @Test func deleteReturnsFalseOnServerErrorAndKeepsEntry() async {
        let vm = makeVM(router(deleteStatus: 500))
        await vm.load()
        let ok = await vm.delete(event(id: "e-person"))
        #expect(ok == false)
        #expect(vm.entries.count == 2)
    }

    // MARK: - event(byID:)

    @Test func eventByIDReturnsMappedEvent() async {
        let single = """
        {"id":"deep-1","camera":"front_door","label":"person","sub_label":null,"start_time":100,"end_time":110,"score":0.9,"has_clip":true,"has_snapshot":true,"zones":[]}
        """
        let vm = makeVM(router(eventByID: single))
        let result = await vm.event(byID: "deep-1")
        #expect(result?.id == "deep-1")
        #expect(result?.detectionClass == .person)
    }

    @Test func eventByIDReturnsNilOnError() async {
        let vm = makeVM { request in
            (Data(), HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: "HTTP/2", headerFields: nil)!)
        }
        let result = await vm.event(byID: "x")
        #expect(result == nil)
    }
}
