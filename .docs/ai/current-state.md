# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`phase-2a` (the Go notifier service — Plan 2A). `main` is at `v0.1` (Plans 1A/1B/1C merged).

## Last Session Summary

**Date**: 2026-05-20

- v0.1 merged to `main` and tagged (M1 "Daily Driver" — connection, live view, events feed).
- Implemented **Plan 2A — the Go notifier service** on branch `phase-2a`: a single-binary Go service that subscribes to Frigate's `frigate/reviews` MQTT topic, filters to alert-onset events, fetches + re-serves the snapshot, and sends APNs pushes. 8 packages, ~28 Go unit tests, Dockerfile builds.

## Build Status

- iOS: builds clean on Xcode 26, iOS 18 deployment target. Tests: 49/49 via `make test`.
- Notifier (Go): `make notifier-test` + `make notifier-build` pass; `go vet` clean; `docker build` succeeds. All unit tests green.
- Notifier **not yet deployed or exercised against real MQTT / real APNs** — that verification happens at the end of Plan 2B, where a real device token exists.
- Event clip playback fails *in the iOS Simulator only* — see "Known Limitations".

## Known Limitations

- **Event clip playback in the iOS Simulator.** Frigate cameras shoot 2560×1920 H.264; the iOS Simulator has no hardware video decoder and fails to play footage above ~1080p (`-11800/-12746`). The clip pipeline (download → passthrough re-mux → play) is correct and was diagnosed end-to-end: the file downloads fine, re-muxes to a standard MP4, and macOS VideoToolbox decodes it — only the Simulator's media pipeline fails. The Event Detail screen shows a simulator-specific message. **Needs verification on a physical device** (expected to work — iPhones decode 4K H.264 in hardware).

## Blockers

- None. Plan 2A (notifier service) is code-complete. Next: Plan 2B (iOS push integration) — needs the Apple Developer portal setup (push capability, APNs `.p8` key, App Group) and brings the notifier end-to-end.

## Open Questions

- Verify event clip playback on a physical device.
- Deploy the notifier container alongside Frigate (happens during Plan 2B verification).

## Notifier (Plan 2A) notes

- Module `refrigate-notifier` under `notifier/`. Run tests with `make notifier-test` (needs `go` on PATH — installed at `/opt/homebrew/bin/go`).
- Pure-Go SQLite (`modernc.org/sqlite`) instead of the v1 spec's cgo `mattn/go-sqlite3` — keeps `CGO_ENABLED=0` so the Docker image is a static binary on `distroless/static`.
- Deps: `eclipse/paho.mqtt.golang`, `sideshow/apns2`, `modernc.org/sqlite`.
- The APNs sender and MQTT subscriber are thin wrappers (no unit tests — integration-verified in Plan 2B). All branching logic (`review`, `notify`, `store`, `snapshot`, `httpapi`, `config`, `frigate`) is unit-tested.

## idb available

`idb` (Facebook iOS Debug Bridge) is installed and working — reinstalled under Python 3.13 via `pipx reinstall fb-idb --python /opt/homebrew/bin/python3.13` (the default Python 3.14 broke its asyncio usage). Usable for driving the simulator: `idb ui tap`, `idb screenshot`, `idb ui describe-all`, `idb file pull --application <bundle-id>/<path>`.

## Plan 1C Deviations

- `#Predicate` macro + `SortDescriptor` key paths over the non-Sendable `CachedEvent` `@Model` class trip Swift 6 strict concurrency. `EventsListScreen` uses a bare `@Query` (fetch-all) and filters/sorts in a computed property; `EventSyncService.prune` sorts in-memory. The prune cap (≤1000 rows) keeps in-memory filtering cheap.
- `prune` semantics: an event is kept only if within the `maxEvents` most-recent AND newer than the retention window — dropped if outside *either*. "Keep if recent OR few" wouldn't bound an active server's cache.
- `EventFilter` is `Hashable` (not just `Equatable`) so SwiftUI's `.id(filter)` can force a re-fetch when the filter changes.
