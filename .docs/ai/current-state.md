# Current State

> Loop-state. Read this first. Narrative history lives in `git log`; the full v1 plan lives in
> `.docs/ai/phases/v1-readiness-spec.md`; decisions in `decisions.md`.

## Branch

`in-app-credentials-editor` (14 commits ahead of origin/main; not pushed). Untracked: `.harness/`,
`refrigate.png`.

## Active milestone

**M3 / v1.0 "Daily Driver, Verified"** — 7-phase plan in `v1-readiness-spec.md`. Currently at
**Phase 0**. The codebase is well-built but the core live + push loop has NEVER been verified on real
hardware against the owner's authenticated server — that, plus a set of confirmed source bugs, is the
gate.

## Plan — Phase 0: Ground-truth verification

Prereq fixes (codeable now, must land before the smokes so verification isn't run on known-wrong
surfaces) — DONE 2026-06-13 (TDD; full suite green; adversarially verified on the diff):
- [x] Event score decode reads nested `data.top_score`/`data.score` (precedence: data.top_score →
  data.score → top-level → 0), with a `try?` guard so a malformed `data` can't abort the batch
  (`FrigateEvent.swift`). Verified: precedence confirmed against Frigate maintainer statements + real
  0.14.1 JSON.
- [x] Filter labels populated from `EventFilter.availableLabels(cameras:including:)` (union of every
  camera's `trackedObjects`, sorted/deduped); `loadCameraOptions` commits only on a successful fetch
  so a transient failure can't permanently empty the filter; `EventFilterSheet` gains a "No objects"
  empty-state (`EventFilter.swift`, `RootView.swift`, `EventFilterSheet.swift`).
- [x] Connection scheme defaults by host SHAPE (not blanket https): IPv4 literal / `.local` /
  unqualified single-label → `http` (LAN, ATS-exempt); dotted public hostname → `https`; explicit
  scheme preserved. `NSAllowsLocalNetworking` added (note: it exempts `.local`+unqualified names;
  IP-literal http is always allowed regardless). `ConnectionViewModel.isLocalNetworkHost`,
  `project.yml`, `ConnectionScreen` footer. Verify: `make test`.

On-device smokes (human verify — need the owner's hardware + deployed notifier):
- [ ] Push pipeline on real MQTT + APNs, exercising delayed-open + motion-only/empty-detections,
  sandbox AND production. Verify: human check on device.
- [ ] WebRTC live reaches a real decoded frame + audio on unmute, LAN, on `frig.finklea.ninja`.
  Verify: human check on device.
- [ ] Authenticated Camera Detail Timeline (auth cookie propagation, MP4/GIF probe+retry, day nav,
  persistence). Verify: human check on device.

## Blockers (user-side, gate the Phase 0 smokes)

- Apple Developer portal: Push + App Groups on `dev.finklea.refrigate`, App Group
  `group.dev.finklea.refrigate`, extension App ID, APNs `.p8` key.
- Install the Refrigate Notifier HA add-on, configure it, expose port 8080 via the reverse proxy.
- TestFlight build on a physical device (distribution target is App Store — see decisions/roadmap).

## Open questions (behavioral defaults accepted; override per-phase if desired)

Notification delivery = at-least-once · empty-detection alert deep-links to camera · snapshots
persist to SQLite · feed auto-update = foreground poll for v1 · read/unread state = in v1 ·
notification grouping + unread badge = in v1 · `/snapshot` stays nonce-only (documented risk). See
spec "Owner decisions" for the resolved scope-gating four.

## Build status

- iOS: `xcodebuild test ... -scheme Refrigate -destination 'platform=iOS Simulator,name=Refrigate-Test'`
  green (~98 tests). Run from repo root after `make generate` when files are added. NOTE: the passing
  event-score test is a FALSE NEGATIVE (synthetic top-level fixture) — see Phase 0.
- Notifier: `make notifier-test` green; `go vet ./...` clean; passes `-race`. Image not rebuilt this
  session (rebuild for the alpine:3.22 base before deploy).
- No CI exists yet (`.github/` absent) — stood up in Phase 4.

## Known limitations

- **Live stream**: WebRTC + latest-snapshot fallback only; HLS is not a Frigate live endpoint (keep
  `HLSPlayer` for recordings/VOD — that's Phase 6). LAN-only for v1.
- **Event clip playback in the iOS Simulator**: Simulator can't decode 2560×1920 H.264; "Show
  Snapshot" is the in-app workaround. Real test needs a physical device. The WebRTC live path is
  permanently device-manual-verify (no simulator regression net).

## Notifier reference

- Module `refrigate-notifier` under `notifier/`; `make notifier-test` (needs `go` at
  `/opt/homebrew/bin/go`). Pure-Go SQLite (`modernc.org/sqlite`, `CGO_ENABLED=0`), WAL +
  `busy_timeout=5000` + `foreign_keys=on`.
- Deps: `eclipse/paho.mqtt.golang`, `sideshow/apns2`, `modernc.org/sqlite`, `golang.org/x/time/rate`,
  `golang.org/x/sync`.
- `*http.Server` w/ timeouts + `signal.NotifyContext` shutdown; POST/DELETE `/devices` rate-limited
  per IP (10/min, burst 5), 4 KiB body cap, unknown JSON rejected; `/readyz` reports MQTT
  connectedness, `/healthz` liveness.
- APNs: 410 deletes token; 400 BadDeviceToken retries opposite env + persists correction.
- Snapshot cache: in-memory 10-min TTL + 256-entry FIFO + per-entry 128-bit nonce, constant-time
  compare. **Phase 3 persists this to SQLite** (current ephemerality drops thumbnails on restart).
- MQTT: randomized ClientID + default CleanSession=true → **can drop alerts on reconnect (Phase 3
  fix)**. Frigate client: 15s timeout, singleflight login, escaped event IDs, 5 MiB snapshot cap.

## iOS push reference (Plan 2B)

- `PushManager.enableNotifications()` requests authorization before persisting `notificationsEnabled`;
  `.denied` → SettingsScreen "Open Settings" deep-link. `syncIfEnabled()` corrects the persisted flag
  if iOS revoked out of band. `retryIfPending()` from SettingsScreen onChange. `deregister()` surfaces
  transport failures (currently fire-and-forget in signOut — **Phase 4 gates teardown on it**).
- NSE: ephemeral session, 15s/20s timeouts, downloadTask cancel in `serviceExtensionTimeWillExpire`.
- `NotificationRouter`: `pendingAt` + 60s freshness + `clearPending()`; consumed at RootView top-level,
  gated on `profileStore.active != nil`; `AppDelegate` parses cold-launch `launchOptions`.
- Entitlement split: `Refrigate.Debug.entitlements` (aps-environment=development) /
  `Refrigate.Release.entitlements` (production) via `project.yml` `settings.configs.{Debug,Release}`.
- Registration secret in Keychain (`dev.finklea.refrigate.notifier`); notifier URL + enabled flag in
  the `group.dev.finklea.refrigate` UserDefaults suite. NSE target is `strict-concurrency: minimal`.

## Plan 1C deviations (events)

- `#Predicate`/`SortDescriptor` key paths over non-Sendable `CachedEvent` trip strict concurrency;
  `EventsListScreen` uses a bare `@Query` (fetch-all) + in-memory filter/sort; `prune` sorts
  in-memory (≤1000-row cap keeps it cheap). **Scaling landmine flagged for post-v1 if cap grows.**
- `prune`: keep an event only if within `maxEvents` most-recent AND newer than retention; dropped if
  outside either. `EventFilter` is `Hashable` so `.id(filter)` forces a re-fetch.

## Tooling

- `idb` (fb-idb) installed under Python 3.13; drives the simulator (screenshot; no tap on physical).
- Workflow that produced the v1 plan: `wf_827b7380-f6d` (raw data: `phases/v1-readiness-data.json`).
