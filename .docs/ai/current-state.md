# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`main`. All of M2 (Plans 2A + 2B, the notifier add-on) was merged from `phase-2a` into `main` on 2026-05-21. The repo is now public at `github.com/TaylorFinklea/refrigate` — also a Home Assistant custom add-on repository. `v0.1` is tagged; `v0.2` will be tagged after the physical-device verification.

## Last Session Summary

**Date**: 2026-05-22

- Implemented **Plan 2A — the Go notifier service**: a single-binary Go service that subscribes to Frigate's `frigate/reviews` MQTT topic, filters to alert-onset events, fetches + re-serves the snapshot, and sends APNs pushes. 8 packages, ~28 Go unit tests.
- Implemented **Plan 2B — the iOS push integration**: a new `Refrigate/Push/` package (`AlertPayload`, `NotificationRouter`, `NotifierSettings`, `PushRegistrationClient`, `PushManager`, `AppDelegate`), a `RefrigateNotificationService` Notification Service Extension that attaches the alert snapshot, app + extension entitlements (push + App Group `group.dev.finklea.refrigate`), a Settings → Notifications section, and a notification-tap deep-link to Event Detail via the new `EventDetailLoader`. 12 new unit tests.
- **2026-05-21 follow-ups**: renamed the bundle identifiers to `dev.finklea.refrigate`; added the app icon; **packaged the notifier as a Home Assistant add-on** (`notifier/` is now a HA add-on — `config.yaml`, `run.sh`, alpine `Dockerfile`; repo root has `repository.yaml`).
- **2026-05-22**: published the repo (public, MIT — `github.com/TaylorFinklea/refrigate`); scrubbed the Apple Team ID out of it (`project.yml` reads `DEVELOPMENT_TEAM` from the env, and the generated `.xcodeproj` is now gitignored); slimmed the notifier add-on config; added `FORKING.md`, `scripts/rebrand.sh`, a `set-up-fork` agent skill (`.claude/skills/`), and a repo `AGENTS.md`. Decided Refrigate stays self-hosted — others fork it, no hosted relay (see `decisions.md`).

## Build Status

- iOS: builds clean on Xcode 26, iOS 18 deployment target, with the new extension target. Tests: 61/61 via `make test`.
- Notifier (Go): `make notifier-test` + `make notifier-build` pass; `go vet` clean; `docker build` succeeds. All unit tests green.
- The notifier and the push path are **not yet exercised against real MQTT / real APNs / a real device** — that verification needs the Apple Developer portal setup and the notifier deployed (see Blockers).
- Event clip playback fails *in the iOS Simulator only* — see "Known Limitations".

## Known Limitations

- **Event clip playback in the iOS Simulator.** Frigate cameras shoot 2560×1920 H.264; the iOS Simulator has no hardware video decoder and fails to play footage above ~1080p (`-11800/-12746`). The clip pipeline (download → passthrough re-mux → play) is correct and was diagnosed end-to-end: the file downloads fine, re-muxes to a standard MP4, and macOS VideoToolbox decodes it — only the Simulator's media pipeline fails. The Event Detail screen shows a simulator-specific message. **Needs verification on a physical device** (expected to work — iPhones decode 4K H.264 in hardware).

## Blockers

- Plans 2A + 2B are both code-complete. The bundle identifiers were renamed to `dev.finklea.refrigate` (2026-05-21); `DEVELOPMENT_TEAM` is read from an environment variable so the team ID stays out of the public repo. M2 is gated on user-side setup that can't be done from code:
  - **Apple Developer portal**: enable Push Notifications + App Groups on the `dev.finklea.refrigate` App ID, create the App Group `group.dev.finklea.refrigate`, register the extension App ID `dev.finklea.refrigate.NotificationService`, and create an APNs `.p8` auth key (Key ID + Team ID feed the notifier).
  - **Install the notifier add-on** in Home Assistant (add this repo as a custom add-on repository → install **Refrigate Notifier**), configure it, and expose its port 8080 through nginx at e.g. `frig.finklea.ninja/notifier/`.
- Then verify end-to-end via a TestFlight build on a physical device: enable notifications in Settings, confirm a real Frigate alert pushes with the snapshot, and that tapping it opens Event Detail.

## Open Questions

- Verify event clip playback on a physical device.
- End-to-end M2 verification (above) — once portal + notifier deployment are done.

## Notifier notes

- Module `refrigate-notifier` under `notifier/`. Run tests with `make notifier-test` (needs `go` on PATH — installed at `/opt/homebrew/bin/go`).
- Pure-Go SQLite (`modernc.org/sqlite`) instead of the v1 spec's cgo `mattn/go-sqlite3` — keeps `CGO_ENABLED=0` so the binary is fully static.
- Deps: `eclipse/paho.mqtt.golang`, `sideshow/apns2`, `modernc.org/sqlite`.
- The APNs sender and MQTT subscriber are thin wrappers (no unit tests — integration-verified end-to-end). All branching logic (`review`, `notify`, `store`, `snapshot`, `httpapi`, `config`, `frigate`) is unit-tested.
- **`notifier/` is a Home Assistant add-on.** `Dockerfile` (alpine + the static Go binary) builds the add-on image; `run.sh` maps the Supervisor's `/data/options.json` to the binary's env vars and discovers HA's MQTT broker; `config.yaml` is the add-on manifest. The Go service still takes pure env-var config — `make notifier-image` builds it, `docker run --entrypoint /usr/local/bin/refrigate-notifier` runs it outside HA. Repo root `repository.yaml` makes the whole repo a custom add-on repository.

## Plan 2B (iOS push) notes

- New package `ios/Refrigate/Push/`. Three singletons (`NotificationRouter`, `NotifierSettings`, `PushManager`, all `@Observable @MainActor`) bridge the UIKit `AppDelegate` to SwiftUI; the `AppDelegate` is installed via `@UIApplicationDelegateAdaptor`.
- `AppDelegate` is `@MainActor`; `UIApplicationDelegate` is `@MainActor` in the SDK so it conforms cleanly, but `UNUserNotificationCenterDelegate` is *not*, so that conformance is `@preconcurrency`.
- The **Notification Service Extension** (`ios/RefrigateNotificationService/`) overrides `SWIFT_STRICT_CONCURRENCY` to `minimal` — see `decisions.md`. It downloads the snapshot from the payload's absolute `imageURL`; it does not need the App Group at runtime.
- `project.yml` is regenerated by `make generate`/`make test` (xcodegen). The extension's `Info.plist` is xcodegen-generated and committed. Entitlements files (`Refrigate.entitlements`, `RefrigateNotificationService.entitlements`) are hand-written and excluded from the `sources` globs.
- Simulator builds (`make test`) don't enforce the push / App Group entitlements, so the suite is green without the portal setup. Device builds need the portal work in Blockers and `DEVELOPMENT_TEAM` set.
- The notifier registration secret lives in the Keychain (`service: dev.finklea.refrigate.notifier`); the notifier URL + enabled flag live in the `group.dev.finklea.refrigate` UserDefaults suite.

## idb available

`idb` (Facebook iOS Debug Bridge) is installed and working — reinstalled under Python 3.13 via `pipx reinstall fb-idb --python /opt/homebrew/bin/python3.13` (the default Python 3.14 broke its asyncio usage). Usable for driving the simulator: `idb ui tap`, `idb screenshot`, `idb ui describe-all`, `idb file pull --application <bundle-id>/<path>`.

## Plan 1C Deviations

- `#Predicate` macro + `SortDescriptor` key paths over the non-Sendable `CachedEvent` `@Model` class trip Swift 6 strict concurrency. `EventsListScreen` uses a bare `@Query` (fetch-all) and filters/sorts in a computed property; `EventSyncService.prune` sorts in-memory. The prune cap (≤1000 rows) keeps in-memory filtering cheap.
- `prune` semantics: an event is kept only if within the `maxEvents` most-recent AND newer than the retention window — dropped if outside *either*. "Keep if recent OR few" wouldn't bound an active server's cache.
- `EventFilter` is `Hashable` (not just `Equatable`) so SwiftUI's `.id(filter)` can force a re-fetch when the filter changes.
