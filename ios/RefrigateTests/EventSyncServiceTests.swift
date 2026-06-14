import Testing
import Foundation
import SwiftData
@testable import Refrigate

@Suite struct EventSyncServiceTests {

    private func event(id: String, start: TimeInterval) -> FrigateEvent {
        // FrigateEvent has only a Decodable init; build one via JSON.
        let json = """
        {"id":"\(id)","camera":"front_door","label":"person","sub_label":null,
         "start_time":\(start),"end_time":null,"top_score":0.9,
         "has_clip":true,"has_snapshot":true,"zones":[]}
        """
        return try! JSONDecoder().decode(FrigateEvent.self, from: Data(json.utf8))
    }

    private func count(_ container: ModelContainer) throws -> Int {
        let context = ModelContext(container)
        return try context.fetchCount(FetchDescriptor<CachedEvent>())
    }

    @Test func ingestInsertsEvents() async throws {
        let container = try EventStore.makeInMemoryContainer()
        let service = EventSyncService(modelContainer: container)

        try await service.ingest([
            event(id: "a", start: 1_000),
            event(id: "b", start: 2_000),
        ])

        #expect(try count(container) == 2)
    }

    @Test func ingestUpsertsDuplicatesById() async throws {
        let container = try EventStore.makeInMemoryContainer()
        let service = EventSyncService(modelContainer: container)

        try await service.ingest([event(id: "a", start: 1_000)])
        try await service.ingest([event(id: "a", start: 1_000)])

        // Same id ingested twice -> still one row (#Unique upsert).
        #expect(try count(container) == 1)
    }

    @Test func deleteRemovesEventById() async throws {
        let container = try EventStore.makeInMemoryContainer()
        let service = EventSyncService(modelContainer: container)
        try await service.ingest([
            event(id: "a", start: 1_000),
            event(id: "b", start: 2_000),
        ])

        try await service.delete(id: "a")

        #expect(try count(container) == 1)
    }

    @Test func pruneDropsEventsBeyondRetention() async throws {
        let container = try EventStore.makeInMemoryContainer()
        let service = EventSyncService(modelContainer: container)

        // Five events, all recent. Retention capped at 2 most-recent.
        let now = Date().timeIntervalSince1970
        try await service.ingest([
            event(id: "a", start: now - 10),
            event(id: "b", start: now - 20),
            event(id: "c", start: now - 30),
            event(id: "d", start: now - 40),
            event(id: "e", start: now - 50),
        ])
        try await service.prune(retentionDays: 30, maxEvents: 2)

        // All within 30 days, so retention keeps the 2 most recent.
        #expect(try count(container) == 2)
    }
}
