import Foundation

/// Persists the last-known camera list per server, so a cold start can render
/// the Cameras grid immediately from disk before `/api/config` returns (gated
/// behind `FeatureFlags.coldStartCache`). Keyed per server so switching profiles
/// never shows another deployment's cameras.
struct CameraListCache {
    private let directory: URL

    init(directoryName: String = "refrigate-cameralist") {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.directory = caches.appendingPathComponent(directoryName, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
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
        guard let data = try? JSONEncoder().encode(statuses) else { return }
        try? data.write(to: fileURL(key: key))
    }
}
