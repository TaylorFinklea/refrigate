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
- Events tab smoke-tested 2026-05-20 against the real Frigate server: feed loads day-grouped, snapshots render, filters/pagination work, Event Detail shows snapshot + metadata. Verified working by the user.
- Event clip playback fails *in the iOS Simulator only* — see "Known Limitations".

## Known Limitations

- **Event clip playback in the iOS Simulator.** Frigate cameras shoot 2560×1920 H.264; the iOS Simulator has no hardware video decoder and fails to play footage above ~1080p (`-11800/-12746`). The clip pipeline (download → passthrough re-mux → play) is correct and was diagnosed end-to-end: the file downloads fine, re-muxes to a standard MP4, and macOS VideoToolbox decodes it — only the Simulator's media pipeline fails. The Event Detail screen shows a simulator-specific message. **Needs verification on a physical device** (expected to work — iPhones decode 4K H.264 in hardware).

## Blockers

- None. M1 "Daily Driver" milestone met (connection + live view + events feed all working). Clip playback needs a physical-device check but is not a milestone blocker.

## Open Questions

- Merge `phase-1a` to `main` as v0.1.
- Verify event clip playback on a physical device.

## idb available

`idb` (Facebook iOS Debug Bridge) is installed and working — reinstalled under Python 3.13 via `pipx reinstall fb-idb --python /opt/homebrew/bin/python3.13` (the default Python 3.14 broke its asyncio usage). Usable for driving the simulator: `idb ui tap`, `idb screenshot`, `idb ui describe-all`, `idb file pull --application <bundle-id>/<path>`.

## Plan 1C Deviations

- `#Predicate` macro + `SortDescriptor` key paths over the non-Sendable `CachedEvent` `@Model` class trip Swift 6 strict concurrency. `EventsListScreen` uses a bare `@Query` (fetch-all) and filters/sorts in a computed property; `EventSyncService.prune` sorts in-memory. The prune cap (≤1000 rows) keeps in-memory filtering cheap.
- `prune` semantics: an event is kept only if within the `maxEvents` most-recent AND newer than the retention window — dropped if outside *either*. "Keep if recent OR few" wouldn't bound an active server's cache.
- `EventFilter` is `Hashable` (not just `Equatable`) so SwiftUI's `.id(filter)` can force a re-fetch when the filter changes.
