import Foundation
import SwiftData

/// Persists Frigate events into the SwiftData cache off the main actor.
/// The @ModelActor macro gives this actor its own ModelContext isolated to
/// the actor, so ingest/prune never race with the main-actor @Query reads.
@ModelActor
actor EventSyncService {
    /// Maps DTOs to CachedEvent rows and saves them. The #Unique constraint on
    /// CachedEvent.id means re-ingesting an existing id updates the row.
    func ingest(_ events: [FrigateEvent]) throws {
        for event in events {
            modelContext.insert(CachedEvent(from: event))
        }
        try modelContext.save()
    }

    /// Removes a single cached event by id — e.g. after deleting a false
    /// positive on the server. Fetches and filters in memory rather than via a
    /// `#Predicate` for the same non-Sendable `@Model` strict-concurrency reason
    /// as `prune`; the prune cap keeps the row count bounded.
    func delete(id: String) throws {
        let matches = try modelContext.fetch(FetchDescriptor<CachedEvent>()).filter { $0.id == id }
        for event in matches {
            modelContext.delete(event)
        }
        try modelContext.save()
    }

    /// Bounds the cache: keeps only events that are within the `maxEvents`
    /// most-recent AND newer than `retentionDays`. An event is dropped if it
    /// falls outside *either* limit — that's what actually caps store growth
    /// (keeping "recent OR few" would let an active server's cache grow
    /// without limit since every event would qualify as recent).
    func prune(retentionDays: Int = 30, maxEvents: Int = 1000) throws {
        // Sort in memory rather than via FetchDescriptor.sortBy — a
        // SortDescriptor keyed on a non-Sendable @Model key path trips
        // Swift 6 strict concurrency checking.
        let all = try modelContext.fetch(FetchDescriptor<CachedEvent>())
            .sorted { $0.startTime > $1.startTime }
        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
        for (index, event) in all.enumerated() {
            let withinCount = index < maxEvents
            let withinTime = event.startTime >= cutoff
            if !withinCount || !withinTime {
                modelContext.delete(event)
            }
        }
        try modelContext.save()
    }
}
