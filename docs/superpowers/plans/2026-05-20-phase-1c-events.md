# Phase 1C — Events Feed Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add an Events tab — a SwiftData-cached, filterable, infinite-scroll feed of Frigate-detected events with an Event Detail screen that plays the event clip.

**Architecture:** Builds on Plans 1A/1B. `/api/events` decodes into a `FrigateEvent` Codable DTO; an `EventSyncService` `@ModelActor` maps DTOs into `CachedEvent` `@Model` rows and persists them off the main actor; `EventsListScreen` reads `CachedEvent` reactively via SwiftData `@Query`. Filters drive both the server query and the `@Query` predicate. Event Detail plays the clip MP4 with the AVPlayer cookie-attach technique from Plan 1B.

**Tech Stack:** Swift 5.10+ · SwiftUI · SwiftData (iOS 18+) · Swift Concurrency · Swift Testing · AVKit · existing xcodegen + WebRTC/KeychainAccess toolchain.

---

## Conventions Used in Every Task

- **TDD** where there's logic to test (DTO decode, query params, sync service, filter mapping). SwiftUI screens are build-verified.
- **Working directory:** `/Users/tfinklea/git/refrigate/`.
- **Test command:** `make test`. **Build command:** `make build`.
- **Branch:** continue on `phase-1a` (Plans 1A + 1B + 1C accumulate before merge).
- **Commit footer:** every commit ends with `Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>`.

---

## File Structure

New files:

```
ios/Refrigate/
├── Frigate/Models/
│   └── FrigateEvent.swift               # Codable DTO for /api/events
├── Events/
│   ├── CachedEvent.swift                # @Model — persisted cache entity
│   ├── EventStore.swift                 # ModelContainer factory + nuke-and-rebuild
│   └── EventSyncService.swift           # @ModelActor — ingest + prune
├── Features/Events/
│   ├── EventFilter.swift                # EventFilter value type + TimeRange
│   ├── EventRow.swift                   # one event row
│   ├── EventsListScreen.swift           # @Query-backed day-grouped feed
│   ├── EventFilterSheet.swift           # filter editing UI
│   ├── EventClipPlayer.swift            # AVPlayer factory for clip MP4s
│   └── EventDetailScreen.swift          # snapshot + clip + metadata
└── (modified)
    ├── Frigate/FrigateClient.swift       # + events(...) and event URL helpers
    ├── App/RefrigateApp.swift            # attach ModelContainer
    └── App/RootView.swift                # Events tab + EventSyncService plumbing

ios/RefrigateTests/
├── FrigateEventTests.swift
├── FrigateClientEventsTests.swift
├── EventSyncServiceTests.swift
├── EventFilterTests.swift
└── Support/Fixtures/events.json
```

---

## Task 1: Bump deployment target to iOS 18

**Files:**
- Modify: `ios/project.yml`

- [ ] **Step 1: Change the deployment target**

In `ios/project.yml`, change:

```yaml
  deploymentTarget:
    iOS: "17.0"
```

to:

```yaml
  deploymentTarget:
    iOS: "18.0"
```

- [ ] **Step 2: Regenerate and run the full suite**

Run:
```bash
make test
```
Expected: project regenerates, all 38 existing tests still pass. (Nothing in Plans 1A/1B uses iOS-17-only behavior, so this is a clean bump.)

- [ ] **Step 3: Commit**

```bash
git add ios/project.yml ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
chore: raise deployment target to iOS 18

iOS 18's SwiftData is materially more stable and unlocks the #Unique
macro that Plan 1C's CachedEvent relies on for upsert-on-insert.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 2: `FrigateEvent` DTO + decode tests

**Files:**
- Create: `ios/RefrigateTests/Support/Fixtures/events.json`
- Create: `ios/RefrigateTests/FrigateEventTests.swift`
- Create: `ios/Refrigate/Frigate/Models/FrigateEvent.swift`

- [ ] **Step 1: Add the events fixture**

Create `ios/RefrigateTests/Support/Fixtures/events.json`:

```json
[
  {
    "id": "1715900000.123456-abc123",
    "camera": "front_door",
    "label": "person",
    "sub_label": "delivery",
    "start_time": 1715900000.123,
    "end_time": 1715900008.456,
    "top_score": 0.87,
    "has_clip": true,
    "has_snapshot": true,
    "zones": ["yard", "driveway"]
  },
  {
    "id": "1715900100.000000-def456",
    "camera": "backyard",
    "label": "dog",
    "sub_label": null,
    "start_time": 1715900100.0,
    "end_time": null,
    "score": 0.62,
    "has_clip": false,
    "has_snapshot": true,
    "zones": []
  }
]
```

> The fixture deliberately exercises: a complete event, an in-progress event (`end_time: null`), a null `sub_label`, an empty `zones`, and the `top_score` vs `score` field variation.

- [ ] **Step 2: Update `project.yml` so the fixture ships in the test bundle**

The `RefrigateTests` target already copies `Support/Fixtures` as resources (configured in Plan 1A). No change needed — `events.json` lands automatically. Verify the existing `RefrigateTests` target in `ios/project.yml` still has:

```yaml
      - path: RefrigateTests/Support/Fixtures
        buildPhase:
          copyFiles:
            destination: resources
            subpath: ""
```

If it does, do nothing. If a regeneration dropped it, restore it.

- [ ] **Step 3: Write the failing tests**

Create `ios/RefrigateTests/FrigateEventTests.swift`:

```swift
import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateEventTests {

    private func fixture() throws -> Data {
        let url = Bundle(for: BundleToken.self).url(forResource: "events", withExtension: "json")
        return try Data(contentsOf: #require(url, "events.json missing from test bundle"))
    }

    @Test func decodesEventArray() throws {
        let events = try JSONDecoder().decode([FrigateEvent].self, from: fixture())
        #expect(events.count == 2)
    }

    @Test func decodesCompleteEvent() throws {
        let events = try JSONDecoder().decode([FrigateEvent].self, from: fixture())
        let event = try #require(events.first { $0.id == "1715900000.123456-abc123" })

        #expect(event.camera == "front_door")
        #expect(event.label == "person")
        #expect(event.subLabel == "delivery")
        #expect(event.score == 0.87)
        #expect(event.hasClip == true)
        #expect(event.hasSnapshot == true)
        #expect(event.zones == ["yard", "driveway"])
        #expect(event.startTime == Date(timeIntervalSince1970: 1715900000.123))
        #expect(event.endTime == Date(timeIntervalSince1970: 1715900008.456))
    }

    @Test func decodesInProgressEventWithScoreFallback() throws {
        let events = try JSONDecoder().decode([FrigateEvent].self, from: fixture())
        let event = try #require(events.first { $0.id == "1715900100.000000-def456" })

        #expect(event.subLabel == nil)
        #expect(event.endTime == nil)
        #expect(event.zones.isEmpty)
        // No top_score field — decoder falls back to `score`.
        #expect(event.score == 0.62)
    }
}

private final class BundleToken {}
```

- [ ] **Step 4: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `FrigateEvent` not found.

- [ ] **Step 5: Implement `FrigateEvent`**

Create `ios/Refrigate/Frigate/Models/FrigateEvent.swift`:

```swift
import Foundation

/// A single Frigate-detected event, decoded from `/api/events`. Plain value
/// type — never persisted directly; mapped into `CachedEvent` for storage.
struct FrigateEvent: Equatable, Identifiable, Sendable {
    let id: String
    let camera: String
    let label: String
    let subLabel: String?
    let startTime: Date
    let endTime: Date?
    let score: Double
    let hasClip: Bool
    let hasSnapshot: Bool
    let zones: [String]
}

extension FrigateEvent: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, camera, label
        case subLabel = "sub_label"
        case startTime = "start_time"
        case endTime = "end_time"
        case topScore = "top_score"
        case score
        case hasClip = "has_clip"
        case hasSnapshot = "has_snapshot"
        case zones
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.camera = try c.decode(String.self, forKey: .camera)
        self.label = try c.decode(String.self, forKey: .label)
        self.subLabel = try c.decodeIfPresent(String.self, forKey: .subLabel)

        let start = try c.decode(Double.self, forKey: .startTime)
        self.startTime = Date(timeIntervalSince1970: start)
        if let end = try c.decodeIfPresent(Double.self, forKey: .endTime) {
            self.endTime = Date(timeIntervalSince1970: end)
        } else {
            self.endTime = nil
        }

        // Frigate exposes the detection confidence as `top_score` on newer
        // builds and `score` on older ones. Prefer top_score, fall back to
        // score, default 0.
        let topScore = try c.decodeIfPresent(Double.self, forKey: .topScore)
        let score = try c.decodeIfPresent(Double.self, forKey: .score)
        self.score = topScore ?? score ?? 0

        self.hasClip = (try c.decodeIfPresent(Bool.self, forKey: .hasClip)) ?? false
        self.hasSnapshot = (try c.decodeIfPresent(Bool.self, forKey: .hasSnapshot)) ?? false
        self.zones = (try c.decodeIfPresent([String].self, forKey: .zones)) ?? []
    }
}
```

- [ ] **Step 6: Run tests**

Run: `make test`
Expected: PASS — 3 `FrigateEventTests` plus the 38 prior tests.

- [ ] **Step 7: Commit**

```bash
git add ios/Refrigate/Frigate/Models/FrigateEvent.swift ios/RefrigateTests/FrigateEventTests.swift ios/RefrigateTests/Support/Fixtures/events.json ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add FrigateEvent DTO decoded from /api/events

Plain Codable value type. Unix-epoch start/end times decode into Date;
the detection score reads top_score with a fallback to score so both
modern and older Frigate builds decode. Three tests cover a complete
event, an in-progress event (null end_time), and the score fallback.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 3: `FrigateClient.events` + event URL helpers

**Files:**
- Modify: `ios/Refrigate/Frigate/FrigateClient.swift`
- Create: `ios/RefrigateTests/FrigateClientEventsTests.swift`

- [ ] **Step 1: Write the failing tests**

Create `ios/RefrigateTests/FrigateClientEventsTests.swift`:

```swift
import Testing
import Foundation
@testable import Refrigate

@Suite struct FrigateClientEventsTests {

    private func eventsFixture() throws -> Data {
        let url = Bundle(for: BundleToken.self).url(forResource: "events", withExtension: "json")
        return try Data(contentsOf: #require(url))
    }

    @Test func eventsRequestHitsApiEventsWithLimit() async throws {
        let json = try eventsFixture()
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (json, response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let events = try await client.events(cameras: [], labels: [], before: nil, after: nil, limit: 50)
        #expect(events.count == 2)

        let url = try #require(session.requests.first?.url)
        #expect(url.path == "/api/events")
        let query = url.query ?? ""
        #expect(query.contains("limit=50"))
    }

    @Test func eventsRequestSerializesFilters() async throws {
        let json = try eventsFixture()
        let session = MockHTTPSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/2", headerFields: nil)!
            return (json, response)
        }
        let client = FrigateClient(
            http: FrigateHTTPClient(baseURL: URL(string: "https://frigate.local")!, session: session)
        )

        let before = Date(timeIntervalSince1970: 1715900000)
        _ = try await client.events(
            cameras: ["front_door", "backyard"],
            labels: ["person"],
            before: before,
            after: nil,
            limit: 25
        )

        let url = try #require(session.requests.first?.url)
        let query = url.query ?? ""
        #expect(query.contains("cameras=front_door,backyard"))
        #expect(query.contains("labels=person"))
        #expect(query.contains("before=1715900000"))
        #expect(query.contains("limit=25"))
    }
}

private final class BundleToken {}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `events` method not found on `FrigateClient`.

- [ ] **Step 3: Add `events` and event URL helpers to `FrigateClient`**

In `ios/Refrigate/Frigate/FrigateClient.swift`, add these methods inside the `FrigateClient` struct (after `webrtcURL`):

```swift
    /// Fetches events from `/api/events`. Empty `cameras`/`labels` mean "all".
    func events(
        cameras: [String],
        labels: [String],
        before: Date?,
        after: Date?,
        limit: Int
    ) async throws -> [FrigateEvent] {
        var query: [String] = ["limit=\(limit)"]
        if !cameras.isEmpty {
            query.append("cameras=\(cameras.joined(separator: ","))")
        }
        if !labels.isEmpty {
            query.append("labels=\(labels.joined(separator: ","))")
        }
        if let before {
            query.append("before=\(Int(before.timeIntervalSince1970))")
        }
        if let after {
            query.append("after=\(Int(after.timeIntervalSince1970))")
        }
        return try await http.get("/api/events?\(query.joined(separator: "&"))")
    }

    /// URL of an event's snapshot still.
    func eventSnapshotURL(id: String) -> URL {
        URL(string: "/api/events/\(id)/snapshot.jpg", relativeTo: http.baseURL)!
    }

    /// URL of an event's recorded clip.
    func eventClipURL(id: String) -> URL {
        URL(string: "/api/events/\(id)/clip.mp4", relativeTo: http.baseURL)!
    }
```

> **Note:** `FrigateHTTPClient.get` percent-encodes nothing in the path; camera/label names in Frigate are lowercase identifiers without spaces, and commas are query-safe, so the raw `?` + `&` join is fine here. If a future Frigate build allows exotic camera names, switch to `URLComponents`.

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — 2 `FrigateClientEventsTests` plus all prior.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Frigate/FrigateClient.swift ios/RefrigateTests/FrigateClientEventsTests.swift
git commit -m "$(cat <<'EOF'
feat: add FrigateClient.events and event snapshot/clip URL helpers

events() builds the /api/events query string from camera/label/time
filters and decodes the response into [FrigateEvent]. Two tests verify
the limit-only request and the fully-filtered request serialize
correctly. Snapshot + clip URL helpers feed the Event Detail screen.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 4: `CachedEvent` `@Model` + `EventStore` container

**Files:**
- Create: `ios/Refrigate/Events/CachedEvent.swift`
- Create: `ios/Refrigate/Events/EventStore.swift`

- [ ] **Step 1: Write `CachedEvent.swift`**

```swift
import Foundation
import SwiftData

@Model
final class CachedEvent {
    #Unique<CachedEvent>([\.id])

    var id: String
    var camera: String
    var label: String
    var subLabel: String?
    var startTime: Date
    var endTime: Date?
    var score: Double
    var hasClip: Bool
    var hasSnapshot: Bool
    var zones: [String]
    var cachedAt: Date

    init(
        id: String,
        camera: String,
        label: String,
        subLabel: String?,
        startTime: Date,
        endTime: Date?,
        score: Double,
        hasClip: Bool,
        hasSnapshot: Bool,
        zones: [String],
        cachedAt: Date
    ) {
        self.id = id
        self.camera = camera
        self.label = label
        self.subLabel = subLabel
        self.startTime = startTime
        self.endTime = endTime
        self.score = score
        self.hasClip = hasClip
        self.hasSnapshot = hasSnapshot
        self.zones = zones
        self.cachedAt = cachedAt
    }

    convenience init(from event: FrigateEvent, cachedAt: Date = .now) {
        self.init(
            id: event.id,
            camera: event.camera,
            label: event.label,
            subLabel: event.subLabel,
            startTime: event.startTime,
            endTime: event.endTime,
            score: event.score,
            hasClip: event.hasClip,
            hasSnapshot: event.hasSnapshot,
            zones: event.zones,
            cachedAt: cachedAt
        )
    }

    /// UI-friendly object label, e.g. "person" -> "Person".
    var displayLabel: String {
        guard let first = label.first else { return label }
        return first.uppercased() + label.dropFirst()
    }

    /// Event duration in seconds, or nil while the event is still in progress.
    var duration: TimeInterval? {
        endTime.map { $0.timeIntervalSince(startTime) }
    }
}
```

- [ ] **Step 2: Write `EventStore.swift`**

```swift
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
```

- [ ] **Step 3: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 4: Commit**

```bash
git add ios/Refrigate/Events/CachedEvent.swift ios/Refrigate/Events/EventStore.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add CachedEvent @Model and EventStore container factory

CachedEvent is the persisted cache entity, keyed unique on the Frigate
event id via #Unique so inserts upsert. Convenience init maps from the
FrigateEvent DTO. EventStore.makeContainer opens the SwiftData store
and, on failure, deletes + rebuilds it empty — the cache is disposable,
never the source of truth. A separate in-memory container backs tests.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 5: `EventSyncService` `@ModelActor` + tests

**Files:**
- Create: `ios/RefrigateTests/EventSyncServiceTests.swift`
- Create: `ios/Refrigate/Events/EventSyncService.swift`

- [ ] **Step 1: Write the failing tests**

Create `ios/RefrigateTests/EventSyncServiceTests.swift`:

```swift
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
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `EventSyncService` not found.

- [ ] **Step 3: Implement `EventSyncService`**

Create `ios/Refrigate/Events/EventSyncService.swift`:

```swift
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

    /// Drops cached events that are both older than `retentionDays` AND beyond
    /// the `maxEvents` most-recent. Keeps the store bounded.
    func prune(retentionDays: Int = 30, maxEvents: Int = 1000) throws {
        let descriptor = FetchDescriptor<CachedEvent>(
            sortBy: [SortDescriptor(\.startTime, order: .reverse)]
        )
        let all = try modelContext.fetch(descriptor)
        guard all.count > maxEvents else { return }

        let cutoff = Date().addingTimeInterval(-Double(retentionDays) * 86_400)
        for (index, event) in all.enumerated() {
            let withinCount = index < maxEvents
            let withinTime = event.startTime >= cutoff
            if !withinCount && !withinTime {
                modelContext.delete(event)
            }
        }
        try modelContext.save()
    }
}
```

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — 3 `EventSyncServiceTests` plus all prior.

> **If `ingestUpsertsDuplicatesById` fails with a count of 2:** the `#Unique` macro requires the build to be clean — run `make clean && make test` once. `#Unique` upsert only works when the schema's unique constraint registered; a stale DerivedData can miss it.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Events/EventSyncService.swift ios/RefrigateTests/EventSyncServiceTests.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add EventSyncService @ModelActor for off-main-actor persistence

ingest() maps FrigateEvent DTOs into CachedEvent rows; the #Unique id
constraint dedups on save. prune() bounds the store to a 30-day /
1000-event rolling window. The @ModelActor isolation keeps writes off
the main actor so they never race with @Query reads. Three tests cover
insert, upsert-dedup, and prune against an in-memory container.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 6: `EventFilter` value type + mapping tests

**Files:**
- Create: `ios/RefrigateTests/EventFilterTests.swift`
- Create: `ios/Refrigate/Features/Events/EventFilter.swift`

> Built before the list screen because the screen's `@Query` predicate depends on it.

- [ ] **Step 1: Write the failing tests**

Create `ios/RefrigateTests/EventFilterTests.swift`:

```swift
import Testing
import Foundation
@testable import Refrigate

@Suite struct EventFilterTests {

    @Test func emptyFilterHasNoActiveCount() {
        let filter = EventFilter()
        #expect(filter.activeCount == 0)
        #expect(filter.cameras.isEmpty)
        #expect(filter.labels.isEmpty)
        #expect(filter.range == .all)
    }

    @Test func activeCountReflectsSetFiltersAndRange() {
        var filter = EventFilter()
        filter.cameras = ["front_door"]
        filter.labels = ["person", "car"]
        filter.range = .last24h
        // cameras set (1) + labels set (1) + non-.all range (1) = 3
        #expect(filter.activeCount == 3)
    }

    @Test func timeRangeCutoffOrdering() {
        let now = Date()
        #expect(TimeRange.lastHour.cutoff(from: now) < now)
        #expect(TimeRange.lastHour.cutoff(from: now) > TimeRange.last24h.cutoff(from: now))
        #expect(TimeRange.last24h.cutoff(from: now) > TimeRange.last7d.cutoff(from: now))
        #expect(TimeRange.all.cutoff(from: now) == Date.distantPast)
    }
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `make test`
Expected: FAIL — `EventFilter` not found.

- [ ] **Step 3: Implement `EventFilter`**

Create `ios/Refrigate/Features/Events/EventFilter.swift`:

```swift
import Foundation

enum TimeRange: String, CaseIterable, Sendable, Identifiable {
    case lastHour
    case today
    case last24h
    case last7d
    case all

    var id: String { rawValue }

    var label: String {
        switch self {
        case .lastHour: return "Last Hour"
        case .today: return "Today"
        case .last24h: return "Last 24 Hours"
        case .last7d: return "Last 7 Days"
        case .all: return "All Time"
        }
    }

    /// The earliest event time included by this range, measured from `reference`.
    func cutoff(from reference: Date = .now) -> Date {
        switch self {
        case .lastHour: return reference.addingTimeInterval(-3_600)
        case .today: return Calendar.current.startOfDay(for: reference)
        case .last24h: return reference.addingTimeInterval(-86_400)
        case .last7d: return reference.addingTimeInterval(-7 * 86_400)
        case .all: return .distantPast
        }
    }
}

struct EventFilter: Equatable, Sendable {
    var cameras: Set<String> = []
    var labels: Set<String> = []
    var range: TimeRange = .all

    /// Number of distinct active filter dimensions, for the toolbar badge.
    var activeCount: Int {
        var count = 0
        if !cameras.isEmpty { count += 1 }
        if !labels.isEmpty { count += 1 }
        if range != .all { count += 1 }
        return count
    }
}
```

- [ ] **Step 4: Run tests**

Run: `make test`
Expected: PASS — 3 `EventFilterTests` plus all prior.

- [ ] **Step 5: Commit**

```bash
git add ios/Refrigate/Features/Events/EventFilter.swift ios/RefrigateTests/EventFilterTests.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add EventFilter value type with TimeRange

EventFilter holds camera + label sets and a TimeRange; activeCount
drives the toolbar filter badge. TimeRange.cutoff converts a preset
(last hour / today / 24h / 7d / all) into the earliest included Date.
Three tests cover the empty filter, active-count math, and cutoff
ordering.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---


## Task 7: `EventClipPlayer`

**Files:**
- Create: `ios/Refrigate/Features/Events/EventClipPlayer.swift`

- [ ] **Step 1: Write `EventClipPlayer.swift`**

```swift
import AVFoundation
import Foundation

/// Builds an AVPlayer for an event clip MP4. AVPlayer doesn't share
/// HTTPCookieStorage.shared, so the frigate_token cookie is forwarded
/// explicitly via the asset's HTTP headers (same technique as HLSPlayer).
enum EventClipPlayer {
    static func make(clipURL: URL) -> AVPlayer {
        let cookieHeader = HTTPCookieStorage.shared.cookies(for: clipURL)?
            .map { "\($0.name)=\($0.value)" }
            .joined(separator: "; ")
        var headers: [String: String] = [:]
        if let cookieHeader, !cookieHeader.isEmpty {
            headers["Cookie"] = cookieHeader
        }
        let asset = AVURLAsset(
            url: clipURL,
            options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
        )
        let item = AVPlayerItem(asset: asset)
        return AVPlayer(playerItem: item)
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`. `EventClipPlayer` is a standalone new file with no consumers yet — the app still builds clean.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Features/Events/EventClipPlayer.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add EventClipPlayer AVPlayer factory for clip MP4s

Builds an AVPlayer whose AVURLAsset carries the frigate_token cookie
as an explicit HTTP header — AVPlayer's URL stack ignores
HTTPCookieStorage.shared, so authed clip playback needs the header
injection established in Plan 1B.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 8: `EventDetailScreen`

**Files:**
- Create: `ios/Refrigate/Features/Events/EventDetailScreen.swift`

> Built before `EventsListScreen` so the navigation destination it satisfies already exists when Task 9 wires the Events tab — every task in this plan builds green.

- [ ] **Step 1: Write `EventDetailScreen.swift`**

```swift
import SwiftUI
import AVKit

struct EventDetailScreen: View {
    let event: CachedEvent
    let snapshotURL: URL
    let clipURL: URL

    @State private var snapshot: UIImage?
    @State private var clipPlayer: AVPlayer?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                media
                detectionCard
            }
            .padding(Spacing.refL)
        }
        .navigationTitle(event.displayLabel)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadSnapshot() }
    }

    @ViewBuilder
    private var media: some View {
        ZStack {
            if let clipPlayer {
                VideoPlayer(player: clipPlayer)
                    .aspectRatio(16.0/9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                snapshotView
            }
        }
    }

    private var snapshotView: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.refSurfaceElevated)
                .aspectRatio(16.0/9.0, contentMode: .fit)
            if let snapshot {
                Image(uiImage: snapshot)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                ProgressView()
            }
            if event.hasClip {
                Button {
                    let player = EventClipPlayer.make(clipURL: clipURL)
                    clipPlayer = player
                    player.play()
                } label: {
                    Label("Play Clip", systemImage: "play.circle.fill")
                        .font(.refHeadline)
                        .padding(Spacing.refM)
                        .background(.black.opacity(0.6), in: Capsule())
                        .foregroundStyle(.white)
                }
            }
        }
    }

    private var detectionCard: some View {
        RefCard {
            VStack(alignment: .leading, spacing: Spacing.refL) {
                Text("Detection").font(.refHeadline)
                RefMetricRow(label: "Camera", value: event.camera)
                RefMetricRow(label: "Object", value: event.displayLabel)
                if let subLabel = event.subLabel {
                    RefMetricRow(label: "Sub-label", value: subLabel)
                }
                RefMetricRow(label: "Score", value: "\(Int((event.score * 100).rounded()))%")
                RefMetricRow(label: "Started", value: event.startTime.formatted(date: .abbreviated, time: .standard))
                if let duration = event.duration {
                    RefMetricRow(label: "Duration", value: "\(Int(duration.rounded()))s")
                } else {
                    RefMetricRow(label: "Duration", value: "In progress")
                }
                if !event.zones.isEmpty {
                    VStack(alignment: .leading, spacing: Spacing.refS) {
                        Text("Zones").font(.refBody).foregroundStyle(Color.refForegroundMuted)
                        HStack {
                            ForEach(event.zones, id: \.self) { zone in
                                RefChip(text: zone)
                            }
                        }
                    }
                }
            }
        }
    }

    private func loadSnapshot() async {
        let request = URLRequest(url: snapshotURL, timeoutInterval: 10)
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let image = UIImage(data: data) else { return }
        snapshot = image
    }
}
```

- [ ] **Step 2: Build**

Run: `make build`
Expected: `Build Succeeded`. `EventDetailScreen` compiles standalone (it depends only on `CachedEvent`, `EventClipPlayer`, and the design system). It has no consumers yet — Task 9 navigates to it.

- [ ] **Step 3: Commit**

```bash
git add ios/Refrigate/Features/Events/EventDetailScreen.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add Event Detail screen with snapshot + clip playback

EventDetailScreen shows the event snapshot with a Play Clip overlay
that swaps in an AVKit VideoPlayer backed by EventClipPlayer. The
detection card lists camera, object, score, start time, duration, and
zone chips. Built before EventsListScreen so the navigation
destination exists when the Events tab is wired.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 9: `EventRow` + `EventsListScreen` + Events tab

**Files:**
- Create: `ios/Refrigate/Features/Events/EventRow.swift`
- Create: `ios/Refrigate/Features/Events/EventsListScreen.swift`
- Modify: `ios/Refrigate/Thumbnails/ThumbnailService.swift`
- Modify: `ios/Refrigate/App/RefrigateApp.swift`
- Modify: `ios/Refrigate/App/RootView.swift`

- [ ] **Step 1: Write `EventRow.swift`**

```swift
import SwiftUI

struct EventRow: View {
    let event: CachedEvent
    let snapshotURL: URL
    let thumbnails: ThumbnailService

    var body: some View {
        HStack(spacing: Spacing.refL) {
            EventThumbnail(url: snapshotURL, thumbnails: thumbnails)
                .frame(width: 88, height: 56)

            VStack(alignment: .leading, spacing: Spacing.refXS) {
                HStack(spacing: Spacing.refS) {
                    Text(event.displayLabel)
                        .font(.refHeadline)
                        .foregroundStyle(Color.refForeground)
                    if let subLabel = event.subLabel {
                        RefChip(text: subLabel)
                    }
                }
                Text(event.camera)
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
                Text(event.startTime, format: .dateTime.hour().minute().second())
                    .font(.refCaption)
                    .foregroundStyle(Color.refForegroundMuted)
            }

            Spacer()

            if event.hasClip {
                Image(systemName: "play.circle.fill")
                    .foregroundStyle(Color.refAccent)
            }
        }
        .padding(.vertical, Spacing.refXS)
    }
}

/// Event snapshots are static (the event already happened) so this is a
/// one-shot async image load, not a polling thumbnail.
private struct EventThumbnail: View {
    let url: URL
    let thumbnails: ThumbnailService
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.refSurfaceElevated
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .clipped()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(Color.refForegroundMuted)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task {
            image = try? await thumbnails.imageAtURL(url)
        }
    }
}
```

- [ ] **Step 2: Add `imageAtURL` to `ThumbnailService`**

`ThumbnailService` currently keys fetches by camera name (`/api/<camera>/latest.jpg`). Event snapshots are arbitrary URLs, so add a URL-keyed one-shot fetch. In `ios/Refrigate/Thumbnails/ThumbnailService.swift`, add this method inside the actor:

```swift
    /// One-shot fetch + decode of an arbitrary image URL (event snapshots).
    /// Not cached by the camera-keyed cache — events are immutable so the
    /// SwiftUI view's own @State holds the decoded image for its lifetime.
    func imageAtURL(_ url: URL) async throws -> UIImage {
        let request = URLRequest(url: url, timeoutInterval: 10)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw FrigateError.http(status: (response as? HTTPURLResponse)?.statusCode ?? -1, body: nil)
        }
        guard let image = UIImage(data: data) else {
            throw FrigateError.decoding("not an image")
        }
        return image
    }
```

- [ ] **Step 3: Write `EventsListScreen.swift`**

```swift
import SwiftUI
import SwiftData

struct EventsListScreen: View {
    @Query private var events: [CachedEvent]

    private let filter: EventFilter
    private let thumbnails: ThumbnailService
    private let snapshotURL: (CachedEvent) -> URL
    private let onRefresh: () async -> Void
    private let onLoadMore: () async -> Void
    private let onSelect: (CachedEvent) -> Void

    init(
        filter: EventFilter,
        thumbnails: ThumbnailService,
        snapshotURL: @escaping (CachedEvent) -> URL,
        onRefresh: @escaping () async -> Void,
        onLoadMore: @escaping () async -> Void,
        onSelect: @escaping (CachedEvent) -> Void
    ) {
        self.filter = filter
        self.thumbnails = thumbnails
        self.snapshotURL = snapshotURL
        self.onRefresh = onRefresh
        self.onLoadMore = onLoadMore
        self.onSelect = onSelect

        // Build the @Query predicate from the active filter. SwiftData
        // predicates capture the Sets/Date by value.
        let cameras = filter.cameras
        let labels = filter.labels
        let cutoff = filter.range.cutoff()
        let predicate = #Predicate<CachedEvent> { event in
            (cameras.isEmpty || cameras.contains(event.camera))
                && (labels.isEmpty || labels.contains(event.label))
                && event.startTime >= cutoff
        }
        _events = Query(filter: predicate, sort: \CachedEvent.startTime, order: .reverse)
    }

    var body: some View {
        Group {
            if events.isEmpty {
                RefStateView(style: .empty(
                    title: "No Events",
                    message: "Nothing matches the current filter yet.",
                    systemImage: "sparkles"
                ))
            } else {
                List {
                    ForEach(dayGroups, id: \.day) { group in
                        Section(group.title) {
                            ForEach(group.events) { event in
                                Button { onSelect(event) } label: {
                                    EventRow(
                                        event: event,
                                        snapshotURL: snapshotURL(event),
                                        thumbnails: thumbnails
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    loadMoreFooter
                }
            }
        }
        .navigationTitle("Events")
        .task { await onRefresh() }
        .refreshable { await onRefresh() }
    }

    private var loadMoreFooter: some View {
        HStack {
            Spacer()
            ProgressView()
            Spacer()
        }
        .listRowSeparator(.hidden)
        .task { await onLoadMore() }
    }

    private struct DayGroup {
        let day: Date
        let title: String
        let events: [CachedEvent]
    }

    private var dayGroups: [DayGroup] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: events) {
            calendar.startOfDay(for: $0.startTime)
        }
        return grouped.keys.sorted(by: >).map { day in
            DayGroup(day: day, title: dayTitle(day), events: grouped[day] ?? [])
        }
    }

    private func dayTitle(_ day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month().day())
    }
}
```

- [ ] **Step 4: Attach the ModelContainer in `RefrigateApp.swift`**

Replace `ios/Refrigate/App/RefrigateApp.swift`:

```swift
import SwiftUI
import SwiftData

@main
struct RefrigateApp: App {
    let modelContainer: ModelContainer = EventStore.makeContainer()

    var body: some Scene {
        WindowGroup {
            RootView(modelContainer: modelContainer)
                .modelContainer(modelContainer)
        }
    }
}
```

- [ ] **Step 5: Add the Events tab to `RootView.swift`**

Replace `ios/Refrigate/App/RootView.swift` with:

```swift
import SwiftUI
import SwiftData

@MainActor
struct RootView: View {
    let modelContainer: ModelContainer

    @State private var profileStore = ServerProfileStore()
    private let keychain = KeychainStore()
    private let session: HTTPSession = URLSession.shared

    var body: some View {
        Group {
            if let profile = profileStore.active {
                connectedView(for: profile)
            } else {
                ConnectionScreen(
                    viewModel: ConnectionViewModel(
                        session: session,
                        profileStore: profileStore,
                        keychain: keychain
                    )
                )
            }
        }
    }

    @ViewBuilder
    private func connectedView(for profile: ServerProfile) -> some View {
        let http = makeHTTPClient(for: profile)
        let client = FrigateClient(http: http)
        let interceptor = makeInterceptor(http: http, profile: profile)
        let thumbnails = ThumbnailService(session: session, baseURL: profile.serverURL)
        let syncService = EventSyncService(modelContainer: modelContainer)

        TabView {
            NavigationStack {
                ConnectedCamerasList(client: client, thumbnails: thumbnails, onSignOut: signOut)
            }
            .tabItem { Label("Cameras", systemImage: "list.bullet") }

            NavigationStack {
                ConnectedGrid(client: client, thumbnails: thumbnails)
            }
            .tabItem { Label("Grid", systemImage: "square.grid.2x2") }

            NavigationStack {
                ConnectedEvents(
                    client: client,
                    interceptor: interceptor,
                    thumbnails: thumbnails,
                    syncService: syncService
                )
            }
            .tabItem { Label("Events", systemImage: "sparkles") }

            NavigationStack {
                SettingsScreen(profile: profile, onSignOut: signOut)
            }
            .tabItem { Label("Settings", systemImage: "gear") }
        }
    }

    private func makeHTTPClient(for profile: ServerProfile) -> FrigateHTTPClient {
        var http = FrigateHTTPClient(baseURL: profile.serverURL, session: session)
        if let credential = try? keychain.load(for: profile.id) {
            switch credential {
            case .bearer(let token): http.authorization = .bearer(token)
            case .basic(let user, let pass): http.authorization = .basic(username: user, password: pass)
            case .frigateLogin: break
            }
        }
        return http
    }

    private func makeInterceptor(http: FrigateHTTPClient, profile: ServerProfile) -> ReloginInterceptor {
        let keychain = self.keychain
        let id = profile.id
        return ReloginInterceptor(http: http, credential: { try? keychain.load(for: id) })
    }

    private func signOut() {
        if let profile = profileStore.active {
            try? keychain.clear(for: profile.id)
        }
        profileStore.clear()
    }
}

private struct ConnectedCamerasList: View {
    let client: FrigateClient
    let thumbnails: ThumbnailService
    var onSignOut: () -> Void
    @State private var selected: Camera?

    var body: some View {
        CamerasListScreen(
            viewModel: CamerasViewModel(client: client),
            thumbnails: thumbnails,
            onSignOut: onSignOut,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedGrid: View {
    let client: FrigateClient
    let thumbnails: ThumbnailService
    @State private var selected: Camera?

    var body: some View {
        GridScreen(
            viewModel: CamerasViewModel(client: client),
            thumbnails: thumbnails,
            onSelectCamera: { selected = $0 }
        )
        .navigationDestination(item: $selected) { camera in
            CameraDetailScreen(viewModel: detailViewModel(for: camera))
        }
    }

    @MainActor
    private func detailViewModel(for camera: Camera) -> CameraDetailViewModel {
        let webrtc = WebRTCPlayer(signalingURL: client.webrtcURL(camera: camera.name))
        let hls = HLSPlayer(url: client.hlsURL(camera: camera.name))
        let coordinator = StreamCoordinator(webrtc: webrtc, hls: hls, fallbackAfter: .seconds(6))
        return CameraDetailViewModel(camera: camera, coordinator: coordinator)
    }
}

private struct ConnectedEvents: View {
    let client: FrigateClient
    let interceptor: ReloginInterceptor
    let thumbnails: ThumbnailService
    let syncService: EventSyncService

    @State private var filter = EventFilter()
    @State private var selected: CachedEvent?

    var body: some View {
        EventsListScreen(
            filter: filter,
            thumbnails: thumbnails,
            snapshotURL: { client.eventSnapshotURL(id: $0.id) },
            onRefresh: { await refresh() },
            onLoadMore: { await loadMore() },
            onSelect: { selected = $0 }
        )
        .navigationDestination(item: $selected) { event in
            EventDetailScreen(
                event: event,
                snapshotURL: client.eventSnapshotURL(id: event.id),
                clipURL: client.eventClipURL(id: event.id)
            )
        }
    }

    private func refresh() async {
        do {
            let events = try await interceptor.execute { c in
                try await c.events(
                    cameras: Array(filter.cameras),
                    labels: Array(filter.labels),
                    before: nil,
                    after: filter.range == .all ? nil : filter.range.cutoff(),
                    limit: 50
                )
            }
            try await syncService.ingest(events)
            try await syncService.prune()
        } catch {
            // Refresh failure leaves the cached feed visible; nothing to surface.
        }
    }

    private func loadMore() async {
        // Real pagination is wired in Task 10 once the oldest-event cursor lands.
    }
}
```

- [ ] **Step 6: Build**

Run: `make build`
Expected: `Build Succeeded`. `ConnectedEvents` references `EventsListScreen` (this task) and `EventDetailScreen` (Task 8) — both exist, so the app builds clean with all four tabs.

- [ ] **Step 7: Commit**

```bash
git add ios/Refrigate/Features/Events/EventRow.swift ios/Refrigate/Features/Events/EventsListScreen.swift ios/Refrigate/Thumbnails/ThumbnailService.swift ios/Refrigate/App/ ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add Events tab with @Query-backed day-grouped feed

EventsListScreen reads CachedEvent via a SwiftData @Query whose
predicate is built from the active EventFilter at init. Events are
grouped into Today / Yesterday / dated day sections. RefrigateApp
attaches the ModelContainer; RootView gains the Events tab and a
ConnectedEvents wrapper that refreshes through the ReloginInterceptor
and ingests via EventSyncService. ThumbnailService gains a one-shot
imageAtURL for static event snapshots. loadMore is a stub until
Task 10 adds the pagination cursor.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 10: `EventFilterSheet` + pagination + final verification

**Files:**
- Create: `ios/Refrigate/Features/Events/EventFilterSheet.swift`
- Modify: `ios/Refrigate/Features/Events/EventsListScreen.swift` (toolbar filter button)
- Modify: `ios/Refrigate/App/RootView.swift` (the `ConnectedEvents` struct)

- [ ] **Step 1: Write `EventFilterSheet.swift`**

```swift
import SwiftUI

struct EventFilterSheet: View {
    @Binding var filter: EventFilter
    let availableCameras: [String]
    let availableLabels: [String]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Time Range") {
                    Picker("Range", selection: $filter.range) {
                        ForEach(TimeRange.allCases) { range in
                            Text(range.label).tag(range)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section("Cameras") {
                    if availableCameras.isEmpty {
                        Text("No cameras").foregroundStyle(Color.refForegroundMuted)
                    }
                    ForEach(availableCameras, id: \.self) { camera in
                        toggleRow(title: camera, set: $filter.cameras, value: camera)
                    }
                }

                Section("Objects") {
                    ForEach(availableLabels, id: \.self) { label in
                        toggleRow(title: label.capitalized, set: $filter.labels, value: label)
                    }
                }
            }
            .navigationTitle("Filter Events")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear") { filter = EventFilter() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func toggleRow(title: String, set: Binding<Set<String>>, value: String) -> some View {
        Button {
            if set.wrappedValue.contains(value) {
                set.wrappedValue.remove(value)
            } else {
                set.wrappedValue.insert(value)
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(Color.refForeground)
                Spacer()
                if set.wrappedValue.contains(value) {
                    Image(systemName: "checkmark").foregroundStyle(Color.refAccent)
                }
            }
        }
    }
}
```

- [ ] **Step 2: Add a filter toolbar button to `EventsListScreen`**

In `ios/Refrigate/Features/Events/EventsListScreen.swift`, add two stored properties, two init parameters, and a toolbar.

Add to the property list (after `onSelect`):
```swift
    private let onOpenFilter: () -> Void
    private let activeFilterCount: Int
```

Add to `init` parameters (after `onSelect:`):
```swift
        onOpenFilter: @escaping () -> Void,
        activeFilterCount: Int
```

Add to `init` body (after `self.onSelect = onSelect`):
```swift
        self.onOpenFilter = onOpenFilter
        self.activeFilterCount = activeFilterCount
```

Add a `.toolbar` modifier on the `body`'s `Group`, immediately after `.navigationTitle("Events")`:
```swift
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    onOpenFilter()
                } label: {
                    Label(
                        "Filter",
                        systemImage: activeFilterCount > 0
                            ? "line.3.horizontal.decrease.circle.fill"
                            : "line.3.horizontal.decrease.circle"
                    )
                }
            }
        }
```

- [ ] **Step 3: Replace `ConnectedEvents` with the filter + pagination version**

Replace the `ConnectedEvents` struct in `ios/Refrigate/App/RootView.swift` with:

```swift
private struct ConnectedEvents: View {
    let client: FrigateClient
    let interceptor: ReloginInterceptor
    let thumbnails: ThumbnailService
    let syncService: EventSyncService

    @State private var filter = EventFilter()
    @State private var selected: CachedEvent?
    @State private var showingFilter = false
    @State private var availableCameras: [String] = []
    @State private var oldestLoaded: Date?

    private let standardLabels = ["person", "car", "dog", "cat", "bird", "bicycle"]

    var body: some View {
        EventsListScreen(
            filter: filter,
            thumbnails: thumbnails,
            snapshotURL: { client.eventSnapshotURL(id: $0.id) },
            onRefresh: { await refresh() },
            onLoadMore: { await loadMore() },
            onSelect: { selected = $0 },
            onOpenFilter: { showingFilter = true },
            activeFilterCount: filter.activeCount
        )
        .id(filter)  // re-create the screen (and its @Query) when the filter changes
        .navigationDestination(item: $selected) { event in
            EventDetailScreen(
                event: event,
                snapshotURL: client.eventSnapshotURL(id: event.id),
                clipURL: client.eventClipURL(id: event.id)
            )
        }
        .sheet(isPresented: $showingFilter) {
            EventFilterSheet(
                filter: $filter,
                availableCameras: availableCameras,
                availableLabels: standardLabels
            )
        }
        .task { await loadCameraOptions() }
    }

    private func loadCameraOptions() async {
        guard availableCameras.isEmpty else { return }
        let cameras = try? await interceptor.execute { try await $0.cameras() }
        availableCameras = (cameras ?? []).map(\.name)
    }

    private func refresh() async {
        do {
            let events = try await interceptor.execute { c in
                try await c.events(
                    cameras: Array(filter.cameras),
                    labels: Array(filter.labels),
                    before: nil,
                    after: filter.range == .all ? nil : filter.range.cutoff(),
                    limit: 50
                )
            }
            try await syncService.ingest(events)
            try await syncService.prune()
            oldestLoaded = events.map(\.startTime).min()
        } catch {
            // Refresh failure leaves the cached feed visible.
        }
    }

    private func loadMore() async {
        guard let before = oldestLoaded else { return }
        do {
            let events = try await interceptor.execute { c in
                try await c.events(
                    cameras: Array(filter.cameras),
                    labels: Array(filter.labels),
                    before: before,
                    after: filter.range == .all ? nil : filter.range.cutoff(),
                    limit: 50
                )
            }
            guard !events.isEmpty else { return }
            try await syncService.ingest(events)
            let pageOldest = events.map(\.startTime).min()
            // Only advance the cursor if this page actually went older,
            // otherwise the footer would loop forever on the same page.
            if let pageOldest, pageOldest < before {
                oldestLoaded = pageOldest
            } else {
                oldestLoaded = nil
            }
        } catch {
            // Leave the cursor; the footer will retry on next appearance.
        }
    }
}
```

- [ ] **Step 4: Build**

Run: `make build`
Expected: `Build Succeeded`.

- [ ] **Step 5: Run the full test suite**

Run: `make test`
Expected: all tests pass. Counts after Plan 1C:
- Plan 1A/1B carry-over — 38
- `FrigateEventTests` — 3
- `FrigateClientEventsTests` — 2
- `EventSyncServiceTests` — 3
- `EventFilterTests` — 3

**Total: 49.**

- [ ] **Step 6: Commit**

```bash
git add ios/Refrigate/Features/Events/EventFilterSheet.swift ios/Refrigate/Features/Events/EventsListScreen.swift ios/Refrigate/App/RootView.swift ios/Refrigate.xcodeproj
git commit -m "$(cat <<'EOF'
feat: add event filter sheet and infinite-scroll pagination

EventFilterSheet edits camera/label/time-range filters in a Form;
EventsListScreen gains a toolbar filter button whose icon fills when
filters are active. ConnectedEvents drives the .id(filter) trick so
changing the filter re-creates the @Query, loads camera options once,
and paginates: loadMore fetches an older page (before the oldest
loaded timestamp) and advances the cursor only when the page genuinely
goes older, so the footer can't loop. Completes Plan 1C.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

- [ ] **Step 7: Manual smoke test against the real Frigate server**

Build, install, run. Verify:
1. A fourth tab "Events" appears.
2. The Events tab shows recent events grouped by day, each with a snapshot thumbnail.
3. Scrolling to the bottom loads older events.
4. Pull-to-refresh re-syncs.
5. The filter button opens the sheet; selecting a camera/label/range narrows the feed; the toolbar icon fills when filters are active.
6. Tapping an event opens Event Detail with the snapshot + metadata; "Play Clip" plays the recording.
7. Force-quit and relaunch — the Events tab shows cached events before the network returns.
8. Airplane mode — cached events still display and filtering still works.

- [ ] **Step 8: Update `.docs/ai/current-state.md`**

Read the file, then replace its body with:

```markdown
# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`phase-1a` (Plans 1A + 1B + 1C accumulated; ready to merge to `main` as v0.1)

## Last Session Summary

**Date**: <!-- date this plan finishes -->

- Completed Plan 1C: Events tab with a SwiftData-cached, filterable, infinite-scroll feed and an Event Detail screen with clip playback.
- Deployment target raised to iOS 18 (SwiftData #Unique).
- 49 tests passing under `make test`.

## Build Status

- iOS: builds clean on Xcode 26, iOS 18 deployment target.
- Tests: 49/49 passing via `make test`.

## Blockers

- None. The M1 "Daily Driver" milestone is met. Next: merge `phase-1a` to `main`, then Plan 2 (notifier service + APNs).

## Open Questions

- None.
```

- [ ] **Step 9: Update `.docs/ai/roadmap.md`**

Read the file. Check off the Plan 1C items and mark M1 complete:
- `[x]` Implement Plan 1C — events feed.
- `[x]` M1 "Daily Driver" milestone reached.
- Add `[ ]` Merge `phase-1a` to `main` as v0.1.

- [ ] **Step 10: Commit handoff updates**

```bash
git add .docs/ai/current-state.md .docs/ai/roadmap.md
git commit -m "$(cat <<'EOF'
chore: roll handoff state forward past Plan 1C

M1 Daily Driver milestone met — connection, live view, and events feed
all shipping. 49 tests passing.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Troubleshooting

**`#Unique` upsert doesn't dedup (duplicate rows after re-ingest)**

`#Unique` constraints register at schema-build time. A stale DerivedData can carry an old schema without the constraint. Run `make clean && make test`.

**`@Query` doesn't update after `EventSyncService.ingest`**

The `@ModelActor`'s context and the view's `@Query` context must share one `ModelContainer`. `RefrigateApp` builds the container once and passes the same instance to both `.modelContainer(...)` and `RootView(modelContainer:)`. If you see stale data, confirm a single container instance.

**Filter changes don't refresh the feed**

`ConnectedEvents` uses `.id(filter)` so changing the filter re-creates `EventsListScreen` and its `@Query`. `EventFilter` must stay `Equatable` (it is) for `.id()` to detect the change.

**Clip playback is black / fails**

Event clips need the cookie like live HLS did. If a clip 401s, confirm `EventClipPlayer.make` is pulling cookies for the *clip* URL's host (same host as the API, so `HTTPCookieStorage.shared.cookies(for:)` should find `frigate_token`).

**`EventSyncService` init won't compile**

The `@ModelActor` macro synthesizes `init(modelContainer:)`. Don't write your own initializer — just annotate the actor with `@ModelActor` and call `EventSyncService(modelContainer: container)`.

**Pagination footer spins forever**

`loadMore` advances `oldestLoaded` only when a page genuinely returns older events. If the server keeps returning the same newest page, the cursor is set to `nil` and the footer stops. If it still loops, check that `before` is being sent as an integer Unix timestamp.
