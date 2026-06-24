import CryptoKit
import UIKit

/// On-disk JPEG cache of the last-seen camera thumbnails, so a cold start can
/// render the previous frame immediately instead of a blank tile (gated behind
/// `FeatureFlags.coldStartCache`). Bounded by an LRU file cap. Keys include the
/// server origin (the caller passes the full snapshot URL), so two servers'
/// same-named cameras never collide.
actor ThumbnailDiskCache {
    static let shared = ThumbnailDiskCache()

    private let directory: URL
    private let maxFiles: Int

    init(directoryName: String = "refrigate-thumbnails", maxFiles: Int = 150) {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.directory = caches.appendingPathComponent(directoryName, isDirectory: true)
        self.maxFiles = max(1, maxFiles)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func fileURL(forKey key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(digest).appendingPathExtension("jpg")
    }

    /// The last-stored image for `key`, or nil. Touches the file's modification
    /// date so it survives LRU eviction longer (recently-read = recently-used).
    func image(forKey key: String) -> UIImage? {
        let url = fileURL(forKey: key)
        guard let data = try? Data(contentsOf: url), let raw = UIImage(data: data) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        // Decode off-main (on the actor) so the cold-start frame paints without a
        // main-thread decode hitch during scroll.
        return raw.preparingForDisplay() ?? raw
    }

    /// Persist `image` as JPEG under `key`, then evict the oldest files beyond
    /// the cap. No-op if JPEG encoding fails.
    func store(_ image: UIImage, forKey key: String) {
        guard let data = image.jpegData(compressionQuality: 0.8) else { return }
        // Re-create at write time so an iOS Caches purge mid-session doesn't make
        // every subsequent store silently fail.
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL(forKey: key))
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
