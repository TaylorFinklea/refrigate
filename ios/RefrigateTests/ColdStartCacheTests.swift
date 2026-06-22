import Testing
import Foundation
import UIKit
@testable import Refrigate

/// Unit coverage for the cold-start cache primitives (the disk-IO components are
/// server-independent and fully unit-testable). The flag-gated wiring in
/// SignalSnapshot / CamerasDataSource is device-verified separately.
@MainActor
@Suite struct ColdStartCacheTests {
    private func tinyImage() -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: 4, height: 4)
        return UIGraphicsImageRenderer(size: rect.size).image { ctx in
            UIColor.red.setFill(); ctx.fill(rect)
        }
    }

    private func cachesDir(_ name: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(name, isDirectory: true)
    }

    // MARK: - ThumbnailDiskCache

    @Test func thumbnailStoreThenLoadRoundTrips() async {
        let dir = "test-thumbs-roundtrip"
        try? FileManager.default.removeItem(at: cachesDir(dir))
        let cache = ThumbnailDiskCache(directoryName: dir, maxFiles: 10)
        let key = "https://host/api/front_door/latest.jpg|h=540"
        #expect(await cache.image(forKey: key) == nil)
        await cache.store(tinyImage(), forKey: key)
        #expect(await cache.image(forKey: key) != nil)
    }

    @Test func thumbnailEvictsOldestBeyondCap() async {
        let dir = "test-thumbs-evict"
        try? FileManager.default.removeItem(at: cachesDir(dir))
        let cache = ThumbnailDiskCache(directoryName: dir, maxFiles: 2)
        for key in ["a", "b", "c", "d"] { await cache.store(tinyImage(), forKey: key) }
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cachesDir(dir).path)) ?? []
        #expect(files.count == 2)
    }

    // MARK: - CameraListCache + CameraStatus Codable

    @Test func cameraListStoreThenLoadRoundTrips() async {
        let cache = CameraListCache(directoryName: "test-cameralist-rt")
        let key = "https://frigate.local/"
        let statuses = [
            CameraStatus(id: "front_door", displayName: "Front Door", isLive: true, isRecording: true,
                         isOnline: true, lastSeen: Date(timeIntervalSince1970: 1000),
                         detectionText: "Person · 1:00", detectionClass: .person),
            CameraStatus(id: "yard", displayName: "Yard", isLive: false, isRecording: false,
                         isOnline: false, lastSeen: nil, detectionText: "No recent events", detectionClass: nil),
        ]
        await cache.store(statuses, key: key)
        #expect(await cache.load(key: key) == statuses)
    }

    @Test func cameraListMissingKeyIsNil() async {
        let cache = CameraListCache(directoryName: "test-cameralist-missing")
        #expect(await cache.load(key: "never-stored-\(UUID().uuidString)") == nil)
    }

    @Test func cameraStatusCodableRoundTrips() throws {
        let status = CameraStatus(id: "c", displayName: "C", isLive: true, isRecording: false, isOnline: true,
                                  lastSeen: Date(timeIntervalSince1970: 42), detectionText: "x", detectionClass: .vehicle)
        let data = try JSONEncoder().encode(status)
        #expect(try JSONDecoder().decode(CameraStatus.self, from: data) == status)
    }
}
