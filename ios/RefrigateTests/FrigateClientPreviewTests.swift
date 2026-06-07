import Foundation
import Testing
@testable import Refrigate

@Suite struct FrigateClientPreviewTests {
    @Test func previewURLBuildsEscapedCameraRangePath() {
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: MockHTTPSession.ok(json: "{}"))
        )
        let start = Date(timeIntervalSince1970: 1_715_900_000)
        let end = Date(timeIntervalSince1970: 1_715_900_060.25)

        let url = client.cameraPreviewURL(camera: "front door", start: start, end: end, format: .mp4)

        #expect(url.absoluteString == "https://frigate.local/api/front%20door/start/1715900000/end/1715900060.25/preview.mp4")
    }

    @Test func previewClipsDecodeMetadataAndUseRangeEndpoint() async throws {
        let session = MockHTTPSession.ok(json: """
        [
          {
            "camera": "front_door",
            "src": "/clips/previews/front_door/1715900000.5-1715900060.75.mp4",
            "type": "video/mp4",
            "start": 1715900000.5,
            "end": 1715900060.75
          }
        ]
        """)
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let clips = try await client.previewClips(
            camera: "front_door",
            start: Date(timeIntervalSince1970: 1_715_900_000.5),
            end: Date(timeIntervalSince1970: 1_715_900_060.75)
        )

        #expect(clips == [
            TimelinePreviewClip(
                camera: "front_door",
                sourcePath: "/clips/previews/front_door/1715900000.5-1715900060.75.mp4",
                mediaType: "video/mp4",
                startTime: Date(timeIntervalSince1970: 1_715_900_000.5),
                endTime: Date(timeIntervalSince1970: 1_715_900_060.75)
            )
        ])

        let url = try #require(session.requests.first?.url)
        #expect(url.path == "/api/preview/front_door/start/1715900000.5/end/1715900060.75")
    }
}
