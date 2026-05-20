import Foundation
import SwiftData

/// Owns the SwiftData ModelContainer for the event cache. The cache is not the
/// source of truth — if the store can't be opened (schema drift, corruption),
/// it's deleted and rebuilt empty rather than crashing the app.
enum EventStore {
    static func makeContainer() -> ModelContainer {
        let schema = Schema([CachedEvent.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            // Nuke and rebuild: delete the on-disk store, try once more.
            deleteStoreFiles()
            do {
                return try ModelContainer(for: schema, configurations: configuration)
            } catch {
                fatalError("Unrecoverable SwiftData failure: \(error)")
            }
        }
    }

    /// In-memory container for tests.
    static func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([CachedEvent.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    private static func deleteStoreFiles() {
        let fm = FileManager.default
        guard let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        // SwiftData's default store is default.store(+ -wal/-shm) in Application Support.
        for suffix in ["default.store", "default.store-wal", "default.store-shm"] {
            let url = appSupport.appendingPathComponent(suffix)
            try? fm.removeItem(at: url)
        }
    }
}
