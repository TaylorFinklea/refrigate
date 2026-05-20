# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`phase-1a` (Plans 1A + 1B + 1C accumulated; ready to merge to `main` as v0.1)

## Last Session Summary

**Date**: 2026-05-20

- Completed Plan 1C: Events tab with a SwiftData-cached, filterable, infinite-scroll feed and an Event Detail screen with clip playback.
- Deployment target raised to iOS 18 (SwiftData `#Unique`).
- 49 tests passing under `make test`.
- App builds + launches clean; four-tab nav (Cameras / Grid / Events / Settings) confirmed in the simulator.

## Build Status

- iOS: builds clean on Xcode 26, iOS 18 deployment target, complete strict concurrency.
- Tests: 49/49 passing via `make test`.
- Events tab not yet smoke-tested against the real Frigate server (feed load, filters, pagination, clip playback, cold-start cache).

## Blockers

- Manual smoke test of the Events tab. Once verified, the M1 "Daily Driver" milestone is met.

## Open Questions

- Merge `phase-1a` to `main` as v0.1 once the Events tab is smoke-verified.

## Plan 1C Deviations

- `#Predicate` macro + `SortDescriptor` key paths over the non-Sendable `CachedEvent` `@Model` class trip Swift 6 strict concurrency. `EventsListScreen` uses a bare `@Query` (fetch-all) and filters/sorts in a computed property; `EventSyncService.prune` sorts in-memory. The prune cap (≤1000 rows) keeps in-memory filtering cheap.
- `prune` semantics: an event is kept only if within the `maxEvents` most-recent AND newer than the retention window — dropped if outside *either*. "Keep if recent OR few" wouldn't bound an active server's cache.
- `EventFilter` is `Hashable` (not just `Equatable`) so SwiftUI's `.id(filter)` can force a re-fetch when the filter changes.
