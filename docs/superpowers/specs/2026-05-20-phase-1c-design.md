# Phase 1C — Events Feed, Filters, SwiftData Cache

**Status:** Spec under review
**Date:** 2026-05-20
**Owner:** taylor.finklea@gmail.com
**Builds on:** [Phase 1A](2026-05-18-refrigate-design.md) (Foundation) · [Phase 1B](2026-05-18-phase-1b-design.md) (Live view)

## Vision

The third and final piece of the v0.1 "Daily Driver" milestone: browse what Frigate has *detected*. An Events tab with a fast, thumbnail-rich, filterable feed backed by a SwiftData cache so it renders instantly on cold start.

## Goals

- **Events tab** — reverse-chronological, day-grouped, one thumbnail per detected event, infinite-scroll pagination.
- **Event Detail** — event snapshot, clip playback, full metadata.
- **Filters** — by camera, by label, by time range.
- **SwiftData cache** — events persist on-device so the feed shows instantly on cold start and survives going offline; filtering works against the cache without a round-trip.
- **Cold-start prefetch** — a background refresh keeps the cache warm so opening the Events tab feels instant.

## Deployment Target Bump

Plan 1C raises the minimum deployment target from **iOS 17 to iOS 18**. iOS 18's SwiftData is materially more stable and unlocks the `#Unique` macro (uniqueness constraints with automatic upsert-on-insert), which removes the manual fetch-then-update dance. This is a project-wide change applied in the first plan task; nothing in Plans 1A/1B uses iOS-17-only behavior, so the existing code is unaffected.

## Non-Goals

- Frigate's `/api/review` API (alerts/detections grouping) — deferred to Plan 2, where review items map naturally onto notifications.
- Mark-as-reviewed / acknowledge — needs the review API; Plan 2.
- Clip export / share-sheet — Plan 4.
- Event search by free text — not in Frigate's events API surface; skip.
- Editing/deleting events — read-only client for v0.x.

## Approach

### Four-tab navigation

Plan 1C adds the final tab: **Cameras / Grid / Events / Settings**.

### The data layering

```
Frigate /api/events  ──HTTP──▶  FrigateEvent (Codable DTO)
                                      │  map
                                      ▼
                                CachedEvent (@Model)  ◀──┐
                                      │                  │
                                @Query │           upsert │
                                      ▼                  │
                                EventsListScreen     EventSyncService
                                                   (background ModelActor)
```

- **`FrigateEvent`** — a plain `Codable` struct, the shape returned by `/api/events`. Lives in `Frigate/Models/`. Never persisted directly.
- **`CachedEvent`** — a SwiftData `@Model` class. The persisted cache entity and what the UI reads.
- **`EventSyncService`** — a `@ModelActor` that fetches pages from the server and upserts them into the SwiftData store off the main actor.
- **`EventsListScreen`** — reads `CachedEvent` via SwiftData `@Query`. Never touches the network directly; it asks `EventSyncService` to refresh / load-more, and the `@Query` updates reactively as the store changes.

This keeps a clean split: the API client knows HTTP, the sync service knows persistence, the view knows display. Each is independently testable.

### Why the DTO / @Model split

A SwiftData `@Model` class can't cleanly double as a `Codable` decode target — `@Model` synthesizes its own storage and the two macro systems fight. Decoding into a plain `FrigateEvent` struct and then mapping into a `CachedEvent` keeps decoding testable with fixtures (as in Plan 1A) and keeps the persistence entity free of JSON-coding-key noise.

### SwiftData model

```swift
@Model
final class CachedEvent {
    #Unique<CachedEvent>([\.id])

    var id: String          // Frigate event id — unique key
    var camera: String
    var label: String
    var subLabel: String?
    var startTime: Date
    var endTime: Date?
    var score: Double
    var hasClip: Bool
    var hasSnapshot: Bool
    var zones: [String]
    var cachedAt: Date       // when this row was last synced
}
```

**Upsert via `#Unique`.** The `#Unique<CachedEvent>([\.id])` constraint makes SwiftData treat an inserted model with a matching `id` as the same row — inserting a `CachedEvent` whose `id` already exists updates the existing row instead of creating a duplicate. `EventSyncService` therefore just maps each `FrigateEvent` to a fresh `CachedEvent` and inserts it; SwiftData dedups on save. No manual fetch-then-update loop.

**Retention.** The cache is not unbounded. After each refresh, `EventSyncService` prunes `CachedEvent` rows older than a rolling window (default: 30 days OR the 1000 most-recent events, whichever is larger). Prevents the store growing without limit.

### Concurrency

SwiftData's `ModelContext` is **not `Sendable`**. Under the project's complete strict-concurrency setting this is a real constraint:

- `EventSyncService` is a `@ModelActor` — the macro gives it its own `ModelContext` isolated to the actor, so all fetch/upsert/save happens off the main actor without data races.
- The SwiftUI views use `@Query` and the main-actor `ModelContext` from the environment — read-only on the main actor.
- `FrigateEvent` (the DTO) is `Sendable`; it's what crosses from the API layer into the `@ModelActor`. `CachedEvent` instances never cross actor boundaries — only their `PersistentIdentifier`s do, if needed.

### The Events list

- A `@Query` sorted by `startTime` descending.
- **Dynamic filtering:** `@Query`'s predicate is fixed at View init, so `EventsListScreen` takes the active `EventFilter` in its initializer and builds the `FetchDescriptor` predicate there. Changing filters re-creates the view with a new query (standard SwiftData dynamic-query pattern — the filter lives in a parent view's `@State` and is passed down).
- **Day grouping:** the flat `@Query` result is grouped into day sections in the view layer (`Dictionary(grouping:)` by start-of-day).
- **Pagination:** the `@Query` has no fetch limit — it shows everything cached. "Loading more" means `EventSyncService` fetches an *older* page from the server (`before=<oldest cached event's timestamp>`) and upserts; the `@Query` then surfaces the new rows automatically. A footer spinner triggers `loadMore` when it scrolls into view.

### Filters

```swift
struct EventFilter: Equatable, Sendable {
    var cameras: Set<String>        // empty = all cameras
    var labels: Set<String>         // empty = all labels
    var range: TimeRange            // .lastHour / .today / .last24h / .last7d / .all
}
```

- Presented as a sheet from a toolbar button on the Events tab.
- Camera options come from the already-loaded camera list; label options come from the union of labels across cached events plus the standard set (person, car, dog, cat, etc.).
- The filter drives **both** the server query (`cameras=`, `labels=`, `after=`) and the `@Query` predicate, so online and offline behavior match.
- A filter badge on the toolbar button shows how many filters are active.

### Event Detail

```
┌─────────────────────────────┐
│  ← Events     Person · 9:42 │
├─────────────────────────────┤
│                             │
│   [ snapshot or clip ]      │  ← snapshot by default;
│        ▶ Play Clip          │     "Play Clip" swaps to AVPlayer
├─────────────────────────────┤
│ Detection                   │
│   Camera        Front Door  │
│   Label         person      │
│   Score         87%         │
│   Zones    [yard] [drive]   │
│   Started       9:42:13 AM  │
│   Duration      8s          │
└─────────────────────────────┘
```

- Snapshot from `/api/events/<id>/snapshot.jpg`.
- Clip playback: `/api/events/<id>/clip.mp4` via `AVPlayer` + `AVURLAsset` with the cookie header (the technique established in Plan 1B for AVPlayer auth). Only shown when `hasClip` is true.
- Reuses `RefCard`, `RefMetricRow`, `RefChip` from the design system.

## Architecture (file layout additions)

```
ios/Refrigate/
├── Frigate/
│   ├── Models/
│   │   └── FrigateEvent.swift              # NEW — Codable DTO
│   └── FrigateClient.swift                 # MODIFIED — events(filter:before:limit:)
├── Events/                                 # NEW
│   ├── CachedEvent.swift                   # @Model
│   ├── EventStore.swift                    # ModelContainer setup + helpers
│   └── EventSyncService.swift              # @ModelActor — fetch + upsert + prune
├── Features/
│   └── Events/                             # NEW
│       ├── EventsListScreen.swift          # @Query-backed feed
│       ├── EventRow.swift                  # one event row
│       ├── EventFilter.swift               # filter value type + TimeRange
│       ├── EventFilterSheet.swift          # filter editing UI
│       ├── EventDetailScreen.swift
│       └── EventClipPlayer.swift           # AVPlayer wrapper for MP4 clips
└── App/
    ├── RefrigateApp.swift                  # MODIFIED — attach ModelContainer
    └── RootView.swift                      # MODIFIED — Events tab
```

## Frigate API Surface (new this plan)

- `GET /api/events?limit=N&before=<ts>&after=<ts>&cameras=<csv>&labels=<csv>` — event list. Returns an array of event objects.
- `GET /api/events/<id>/snapshot.jpg` — event snapshot still.
- `GET /api/events/<id>/clip.mp4` — event clip.

Event JSON fields consumed: `id`, `camera`, `label`, `sub_label`, `start_time`, `end_time`, `top_score` (or `score`), `has_clip`, `has_snapshot`, `zones`.

## Phasing within Plan 1C

0. **Bump deployment target to iOS 18** in `project.yml`; regenerate; confirm the existing suite still builds + passes.
1. **`FrigateEvent` DTO + `/api/events` client method** — decode fixture, filter params, tests.
2. **SwiftData layer** — `CachedEvent` model, `EventStore` container, `EventSyncService` @ModelActor with `#Unique` upsert + prune. Tested with an in-memory container.
3. **Events list** — `EventsListScreen` + `EventRow`, `@Query`, day grouping, pull-to-refresh, infinite scroll. Wired as the 4th tab.
4. **Filters** — `EventFilter`, `EventFilterSheet`, dynamic `@Query`, toolbar badge.
5. **Event Detail** — `EventDetailScreen` + `EventClipPlayer`, snapshot + clip + metadata.

Each chunk leaves the app runnable.

## Testing Strategy

- **Unit tests (Swift Testing):**
  - `FrigateEvent` decoding from a captured `/api/events` fixture (including missing `sub_label`, missing `end_time` for in-progress events).
  - `FrigateClient.events` — filter params serialize into the query string correctly (cameras/labels CSV, before/after timestamps).
  - `EventSyncService` against an **in-memory `ModelContainer`**: first sync inserts; re-sync of the same ids updates in place (no duplicates); prune drops rows outside the retention window.
  - `EventFilter` → predicate / query-string mapping.
- **No UI tests** for the feed itself; `@Query`-backed SwiftUI is hard to unit test meaningfully. Covered by manual smoke.
- **Manual smoke:** events load against the real server, filters narrow correctly, pagination pulls older events, clip plays, cold-start shows cached events before the network returns.

## Risks

| Risk | Mitigation |
|---|---|
| A SwiftData store can still get into a bad state (schema mismatch, corruption) | Cache is not the source of truth — a corrupt store is recoverable by deleting + re-syncing. `EventStore` includes a "nuke and rebuild" path if the container fails to open. |
| `@ModelActor` + strict concurrency friction | `EventSyncService` is the only writer and is fully actor-isolated; views are read-only on the main context. DTO (`FrigateEvent`) is the only type crossing the boundary and is `Sendable`. |
| `/api/events` field names vary across Frigate versions (`score` vs `top_score`) | Decoder accepts both with a fallback; documented tested versions in the README. |
| Dynamic `@Query` re-creation on filter change can flash the list | Acceptable for v0.x; the cache makes re-render fast. Revisit if it feels janky in smoke. |
| Event clips can be large on cellular | Clip only loads on explicit "Play Clip" tap, never auto-plays. |
| Cache grows unbounded | `EventSyncService` prunes to a 30-day / 1000-event rolling window after each sync. |

## Acceptance Criteria

- Four tabs render on iPhone and iPad: Cameras / Grid / Events / Settings.
- Events tab shows recent events, newest first, grouped by day, each with a thumbnail.
- Scrolling to the bottom loads older events (server pagination via `before`).
- Pull-to-refresh re-syncs the newest events.
- The filter sheet narrows the feed by camera, label, and time range; an active-filter badge shows on the toolbar.
- Tapping an event opens Event Detail with snapshot, metadata, and — when a clip exists — working clip playback.
- Cold start: the Events tab shows cached events immediately, before the network round-trip completes.
- Going offline (airplane mode) still shows the cached feed and lets filters work against it.
- All unit tests pass under `make test`.

---

*Completing Plan 1C reaches the M1 "Daily Driver" milestone. Plan 2 (notifier service + APNs) is specified next.*
