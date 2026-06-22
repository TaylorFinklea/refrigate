import Foundation

/// Persists the last-known camera list per server, so a cold start can render
/// the Cameras grid immediately from disk before `/api/config` returns (gated
/// behind `FeatureFlags.coldStartCache`). Keyed per server so switching profiles
/// never shows another deployment's cameras. An `actor` so its disk IO + JSON
/// coding run off the main thread, and bounded by a small file cap so cycling
/// through many profiles can't grow it without limit.
actor CameraListCache {
    private let directory: URL
    private let maxFiles: Int

    init(directoryName: String = "refrigate-cameralist", maxFiles: Int = 12) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.directory = caches.appendingPathComponent(directoryName, isDirectory: true)
        self.maxFiles = max(1, maxFiles)
    }

    private func fileURL(key: String) -> URL {
        let safe = String(key.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "-" })
        return directory.appendingPathComponent(safe.isEmpty ? "default" : safe).appendingPathExtension("json")
    }

    func load(key: String) -> [CameraStatus]? {
        guard let data = try? Data(contentsOf: fileURL(key: key)) else { return nil }
        return try? JSONDecoder().decode([CameraStatus].self, from: data)
    }

    func store(_ statuses: [CameraStatus], key: String) {
        // Create at write time (not init): keeps the flag-off filesystem footprint
        // empty, and survives an iOS Caches purge mid-session.
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(statuses) else { return }
        try? data.write(to: fileURL(key: key))
        evictIfNeeded()
    }

    private func evictIfNeeded() {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey]),
            files.count > maxFiles else { return }
        let sorted = files.sorted { lhs, rhs in
            let l = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let r = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return l < r
        }
        for file in sorted.prefix(files.count - maxFiles) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
