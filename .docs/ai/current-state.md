# Current State

> Loop-state. Read this first. Narrative history lives in `git log`; the full v1 plan lives in
> `.docs/ai/phases/v1-readiness-spec.md`; decisions in `decisions.md`.

## Branch

**2026-06-18 (NOT pushed; on `in-app-credentials-editor`):** Camera detail reworked into a unified
**Apple-Home surface** (owner picked hdeck option B) — tabs gone, live-by-default + bottom
`ZoomableScrubber`, scrub-into-past → recorded HLS in the main surface, LIVE pill + play/pause, restored
"updated Ns ago" badge. New `CameraScrubberViewModel` + shared `RecordedPlayerLayer` + `ZoomableScrubber.playheadDate`.
Build green, 134 tests. **Device-only verify (WebRTC + HLS need the server) — needs a TestFlight build to test.**
decisions.md [2026-06-18]; 3 fast-follows in roadmap (event ticks, dead `CameraTimelineScreen` cleanup, recorded-audio mute).

**2026-06-18 cameras-grid follow-up (NOT pushed):** owner on build 6 — grid thumbnails slow + no
"updated" chip (the restored badge had landed on camera *detail*, not the grid). Fixed on the grid:
`SignalSnapshot` now surfaces `lastUpdatedAt` + requests downscaled `latest.jpg?h=` frames; live tiles
5s refresh + cache-busted initial load; non-interactive `ThumbnailUpdateBadge` chip on cards. 134 tests;
adversarially verified (workflow `wf_51931b9a`, 0 correctness bugs). **NOTE: build 6 ALREADY has the
Apple-Home camera-detail rework (08e83d3) — if the owner still sees Timeline/Live tabs they're on build 5;
update in TestFlight. This grid fix needs build 7.**

**2026-06-16 session (NOT pushed; on `in-app-credentials-editor`):** TestFlight **build 3** uploaded
(`d32c612`; CLI upload now works via `scripts/ios-testflight.sh` + account-level ASC key — Organizer
no longer needed). iPad owner-feedback fixes (`f775a87`: 16:9 tiles + tappable scrubber). 5-model
bug hunt + fixes (`37d1d88`; scorecard updated). Honest iPad Timeline viewer Phase 1 (`537c2ef`).
**In progress:** iPad sidebar camera list (sonnet agent, main tree). v1 = feature-complete; last gate
is owner on-device verify. See roadmap Now + decisions.md [2026-06-16].

`in-app-credentials-editor` → **published to `main` + pushed 2026-06-14**. Untracked left local:
`refrigate.png`, `.harness/` local dashboard state (the `timeline-ia-b` design prompt + report ARE
committed). `build/` gitignored.

**Active side-track**: UI/UX/IA redesign — Unified Timeline **"Signal × Track" IMPLEMENTED in SwiftUI
2026-06-15** (`ios/Refrigate/Features/Timeline/`, commits 2095225/d51c2c0/ebf5629). iPhone + iPad,
mock-driven + previews, Timeline = default tab, events-only degraded path live; builds green + suite
passes. **Sim-verified 2026-06-15** (iPhone + iPad, dark+light, all 5 screens via a temp gallery
harness now removed; caught+fixed a Jump-to-Live wrap). macOS + live clip playback deferred (old
Events tab kept).
See decisions.md [2026-06-15 Signal] + roadmap follow-ons. The Direction-B HTML mock-ups
(`.harness/timeline-ia-b/`) were superseded by claude design's "Signal × Track" bundle.
**Feature round 2026-06-15** (decisions.md [feature round]): Timeline filter, real snapshots, clip
playback, delete+alert, 20s poll, skeleton, permanent DEBUG gallery harness (`-uiScreen`),
`TimelineFilterTests`. **+ Cameras tab now the Signal gallery** (`SignalCamerasContainer`, live data,
real snapshots, live detail nav, deep-link; old browser removed; reviewed no high/med). Timeline +
Cameras both redesigned. **+ Settings reskinned + old Events tab RETIRED** (Timeline replaces it;
new detail has share parity; event deep-links → Timeline). **App is now the redesign's clean 3-tab
IA (Timeline/Cameras/Settings) — no leftover old screens.** Sim-verified (each screen + 3-tab smoke);
live paths (snapshot/clip/delete/share/camera nav/event deep-link) need a server for real media.
**+ Cleanup done** (removed old screens; kept the SwiftData `CachedEvent` layer the camera-detail
timeline @Querys). **+ Dynamic Type + live-glance snapshots. + PHASE 6 IMPLEMENTED** (recordings API
+ `FootageScrubberBuilder` + `RecordedPlayer` HLS `/vod` + recorded scrubber via Event Detail
"Timeline"; multi-camera probe flips off "Recordings unavailable"; adversarially reviewed). decisions.md
[2026-06-15 Phase 6]. **Phase 5 + Phase 6 (both REQUIRED for v1) now done → v1 is feature-complete;
the last gate is OWNER ON-DEVICE VERIFICATION** of all live paths (recorded playback/scrub, real
snapshots, clip/delete/share, camera nav, event deep-link). macOS target still deferred.

## Active milestone

**M3 / v1.0 "Daily Driver, Verified"** — 7-phase plan in `v1-readiness-spec.md`.
- **Phase 0 prereq fixes**: DONE (commit f450297 — score decode, filter labels, https+ATS).
- **Phase 0 on-device smokes**: DEFERRED at owner's request ("skip that for the next phase") — still
  pending, gated on the owner's hardware/portal/notifier setup (see Blockers).
- **Phase 1 — live-view reliability hardening**: DONE 2026-06-13. Device-manual-verify still pending.
- **Phase 2 — events correctness + management + ergonomics**: DONE 2026-06-13.
- **Phase 3 — notification reliability**: DONE 2026-06-13 (MQTT at-least-once, latency, grouping,
  snapshot SQLite durability, empty-detection → camera deep-link, APNs routing test). Tail deferred:
  PushManager tests (protocol-seam refactor), MQTT-glue test, real-broker reconnect smoke.
- **Phase 4 — UX + release-independent fixes**: DONE 2026-06-14 (sign-out cookie clear, global tint,
  version single-source app+extension @ 0.3.0, GitHub Actions CI).
- **Phase 5 — App-Store ceremony**: CODE DONE 2026-06-14 (privacy manifest, export-compliance key,
  keychain `.whenUnlockedThisDeviceOnly`; +orientation/extension-name upload-validation fixes).
  Archive at `build/Refrigate.xcarchive` (0.3.0/1). **PENDING: owner finishes the Organizer
  upload → TestFlight** (see roadmap Now). TestFlight-beta-only until Phase 6.
- **Next up: Phase 6** (continuous-recordings timeline, XL).

## Plan

**Phase 1 — Live-view reliability hardening: DONE 2026-06-13** (this session). Decisions recorded in
`decisions.md` [2026-06-13]. Coordinator state machine unit-tested (11 tests); WebRTC-player behavior
compile-verified + 2× adversarial review (which caught a reconnect-killing blocker + 6 majors the
simulator can't surface). Full suite green (144 checks). What landed:
- [x] `.playing` gated on first decoded frame (`RTCVideoViewDelegate.didChangeVideoSize` one-shot
  latch); track-attach no longer yields `.playing` (`WebRTCPlayer.swift`).
- [x] Unified `RTCPeerConnectionState` observer; `.failed`/`.closed`→fail, `.disconnected`→5s grace
  re-check, `.connected`→recovery; pc-identity guards on all callbacks.
- [x] Fallback-independent negotiation deadline; generation-guarded bounded auto-reconnect (backoff,
  default 3 attempts, `.failed` only after exhaustion); cached mute re-applied on `.playing`
  (`StreamCoordinator.swift`).
- [x] Audio moved to `RTCAudioSession` (supersedes 2026-06-10 AVAudioSession); activate-on-first-unmute
  / deactivate-on-teardown, off the main actor (`AppAudioSessionConfigurator.swift`).
- [x] scenePhase teardown on background + restart on real background round-trip only; idempotent
  `start()` + fresh state channel per start (`CameraDetailScreen.swift`, `WebRTCPlayer.swift`).
- **Device-manual-verify pending**: decoded frames + audio-on-unmute on `frig.finklea.ninja` (LAN);
  drop→reconnect recovery; backgrounding releases the connection.

**Deferred (owner: "skip that") — Phase 0 on-device smokes**, still pending, gated on the Blockers below:
- [ ] Push pipeline on real MQTT + APNs (delayed-open + motion-only/empty-detections, sandbox + prod).
- [ ] WebRTC live decoded frame + audio on unmute, LAN. *(folds into Phase 1 device-verify above.)*
- [ ] Authenticated Camera Detail Timeline (auth cookie, MP4/GIF probe+retry, day nav, persistence).

**Phase 2 — events correctness + management + ergonomics: DONE 2026-06-13** (commit pending). Decisions
in `decisions.md` [2026-06-13 Phase 2]. Delete-false-positive (server-source-of-truth + best-effort
local + confirm dialog), fullscreen/landscape/pinch-zoom for live (fullScreenCover + ZoomableContainer)
and clip (AVPlayerViewController, PiP off), durable clip share (age-out caches dir), 15s tab-gated
cursor-neutral foreground poll. +2 client/store tests; adversarial review caught + fixed 4 root causes.
**default-to-Live deferred** (contradicts 2026-06-06 Timeline-first preference — owner to decide).

**Phase 3 — notification reliability: DONE 2026-06-13** (notifier Go + iOS). Part 1: MQTT
at-least-once, bounded snapshot-fetch timeout + concurrent fan-out, thread-id grouping +
collapse-id + expiration. Part 2: snapshots persisted to SQLite (`store` snapshots table, 24h
TTL, survives restart; cache wraps a `Repo`), empty-detection alert → camera deep-link (iOS
NotificationRouter `pendingCamera` + RootView/ConnectedCameras navigation), APNs `clientFor`
routing extracted + tested. Notifier fully unit-tested (`make notifier-test`, `-race`, vet);
iOS router tested; full iOS suite 148 green. Decisions in `decisions.md` [2026-06-13 Phase 3 parts 1+2].

**Phase 3 tail (deferred, low-value)**: PushManager unit tests (needs a protocol-seam refactor —
system-coupled to UNUserNotificationCenter/UIApplication + fire-and-forget Tasks); a trivial
MQTT-glue test; real-broker reconnect-redelivery smoke (needs a live broker — infra verification).

**Phase 4 — DONE 2026-06-14** (iOS): sign-out clears the Frigate cookie (host-based, tested matcher);
`.tint(refAccent)` app-wide; version single-sourced from `$(MARKETING_VERSION)`/`$(CURRENT_PROJECT_VERSION)`
for app AND NotificationService extension (0.3.0 — adversarial review caught the extension still
hardcoding 1.0, an App-Store upload mismatch; fixed); GitHub Actions CI (`.github/workflows/ci.yml`,
Linux notifier + macOS iOS, verified against current runner images). Cameras→NavigationSplitView
deferred (grid doesn't fit a sidebar). Decisions in `decisions.md` [2026-06-14 Phase 4]. Full iOS
suite 154 green.

**Phase 5 — App-Store ceremony: CODE DONE 2026-06-14** (commits 65dd113 + c9d6408). Decisions in
`decisions.md` [2026-06-14 Phase 5]. PrivacyInfo.xcprivacy (audited required-reason APIs),
`ITSAppUsesNonExemptEncryption=false`, keychain `.whenUnlockedThisDeviceOnly` (both stores; NSE
verified not to read keychain), orientations + `.appex` CFBundleDisplayName (upload-validation
fixes). Archive built + validated locally (`build/Refrigate.xcarchive`, 0.3.0/1). **PENDING owner
action: Organizer → Distribute → App Store Connect → Upload → TestFlight** (roadmap Now). Build is
TestFlight-beta-only until Phase 6 + on-device verification close.

**Next up: Phase 6** (continuous-recordings `/vod` timeline — XL). REQUIRED for v1 per owner decisions.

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
