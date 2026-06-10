# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`in-app-credentials-editor`. M2 is code-complete + hardened + UX-polished. Repo is public at `github.com/TaylorFinklea/refrigate` (also a Home Assistant custom add-on repository). `v0.1` is tagged; `v0.2` will be tagged after the physical-device verification.

## Last Session Summary

**Date**: 2026-06-10 — AVAudioSession launch setup for live audio routing

- Completed roadmap `Next` item: app launch now prepares WebRTC-friendly audio routing.
- Added `AppAudioSessionConfigurator` to set `AVAudioSession` category `.playAndRecord`, mode `.videoChat`, and options `.defaultToSpeaker` + `.allowBluetoothHFP`.
- `RefrigateApp.init()` calls the non-throwing launch helper; configuration failures are logged and do not abort launch.
- The launch setup deliberately does not call `setActive`; WebRTC/playback keeps responsibility for activation timing.

Verify: red `AudioSessionConfiguratorTests` compile failed on missing configurator; focused test green; full `xcodebuild test ... | xcbeautify` green (98 tests); XcodeBuildMCP simulator build/run succeeded and launched `dev.finklea.refrigate`.

## Previous Session — iPad landscape 4-column grid polish

**Date**: 2026-06-10 — iPad landscape 4-column grid polish

- Completed roadmap `Next` item: compact camera grid is now width-aware.
- Compact grid remains 2 columns on compact width, 3 columns on regular screens below 900pt, and becomes 4 columns on wide regular screens (iPad landscape class).
- Large grid remains a single column at every width.
- `CamerasScreen` now measures available width around the non-lazy camera browser and passes it into the layout helper.

Verify: red `CameraBrowserLayoutTests.compactGridUsesFourColumnsOnWideRegularScreens` failed on missing width-aware API; focused test green; full `xcodebuild test ... | xcbeautify` green (96 tests); XcodeBuildMCP iPad simulator build/run succeeded and portrait compact-grid screenshot rendered demo cameras.

## Previous Session — Camera Detail Timeline smoke pass

**Date**: 2026-06-07 — Camera Detail Timeline smoke pass

- User server `https://frig.finklea.ninja` reachable but unauthenticated probe returns HTTP 401, so authenticated real-server smoke is still pending.
- Public `https://demo.frigate.video` smoke verified Frigate 0.17.1 preview metadata and media paths:
  - `/api/preview/beach/start/<now-24h>/end/<now>` and `/api/preview/orlando/start/<now-24h>/end/<now>` return arrays with `camera`, `src`, `type`, `start`, `end`.
  - 60s stitched MP4 previews return HTTP 200 `video/mp4` in ~0.96–1.12s; 60s GIF returns HTTP 200 `image/gif` in ~0.97s.
  - AVFoundation loads downloaded MP4 (`8.360s`, 1 track); ImageIO decodes GIF (`70` frames).
- Simulator smoke on `Refrigate-Test`: injected demo no-auth profile into app defaults, launched app, verified Cameras list loads `Beach` + `Orlando` thumbnails.
- Blocked: non-interactive harness has screenshot only, no tap/UI-describe tool; AppleScript window control hung under macOS permissions. Camera Detail Timeline screen still needs manual/physical-device UI smoke.

Verify: `xcodebuildmcp build_run_sim` succeeded; direct curl/media checks above succeeded. No code changed.

## Previous Session — Camera Detail Timeline implementation

**Date**: 2026-06-07 — Camera Detail Timeline implementation

- Implemented Camera Detail `Timeline` / `Live` modes; default `Timeline`, persisted selection, Live starts WebRTC only when selected.
- Added authenticated Frigate preview metadata/media support: `/api/preview/<camera>/start/<start>/end/<end>` plus MP4/GIF stitched previews.
- Added current-day timeline hero/lane with preview metadata blocks, event-derived fallback blocks, event chips, day controls, and capped scrub/jump preview ranges.
- Added adaptive MP4/GIF preview loader with remembered working format and friendly unavailable/failed states.
- Report: `.docs/ai/phases/camera-detail-timeline-report.md`.
- Pending: real-server/device smoke for metadata, MP4/GIF playback, and 60-second cap latency.

Verify: `bash -o pipefail -c "xcodebuild test -project ios/Refrigate.xcodeproj -scheme Refrigate -destination 'platform=iOS Simulator,name=Refrigate-Test' | xcbeautify"` green (95 tests).

## Previous Session — camera browser preload + reorder

**Date**: 2026-06-05 — camera browser preload + reorder

User found bottom cameras did not load thumbnails until scrolled into view, and wanted camera rearranging next.
- Replaced main Cameras tab `List` / `LazyVGrid` rendering with non-lazy `ScrollView` + `VStack` / fixed-row `HStack` grids so every `RefThumbnail` appears and starts polling with the screen.
- Added persisted `CameraOrder` backed by `@AppStorage("cameraOrder")`; known cameras follow saved order, new cameras append in server order, missing cameras are ignored.
- Added toolbar reorder button and `CameraReorderSheet` with native move handles; order applies across list / compact grid / large grid.

Verify: red `CameraOrderTests` failed on missing model; `make test` green (86 tests).

## Previous Session — thumbnail elapsed timer fix

**Date**: 2026-06-05 — thumbnail elapsed timer fix

User found the thumbnail refresh timer misleading.
- `ThumbnailTimestampFormatter.compactText` now shows elapsed seconds under 60s (`45s`), whole minutes under 1h, whole hours through exactly 24h, then `Long ago`.
- `ThumbnailUpdateBadge` timeline ticks every 1s so the visible seconds count advances between refreshes.

Verify: red formatter tests caught old `Now` + `1d` behavior; `make test` green (82 tests).

## Previous Session — unified Cameras browser

**Date**: 2026-06-05 — unified Cameras browser

User found separate Cameras and Grid navigation not useful.
- Removed the separate Grid tab; bottom/sidebar nav is now Cameras, Events, Settings.
- Cameras tab now owns a persisted segmented layout picker: list, compact grid, large grid.
- Compact grid preserves the previous Grid tab density: 2 columns compact width, 3 columns regular width.
- Large grid is always one column, full-width camera tiles.
- Camera list rows now keep the thumbnail update badge tappable while row metadata navigates to Camera Detail.
- Camera Detail navigation for all camera layouts now flows through one `NavigationStack`.

Verify: `make test` green (81 tests). New tests cover layout fallback and compact/large grid column counts.

## Previous Session — thumbnail update clock badge

**Date**: 2026-06-05

User requested a HomeKit-like thumbnail "last updated" affordance on Cameras + Grid while physical-device testing.
- Added `ThumbnailSnapshot(image, updatedAt)` and `ThumbnailService.snapshot/refreshSnapshot` so UI reflects last successful JPEG fetch time.
- `RefThumbnail` can report `lastUpdatedAt` through a binding while preserving existing image-only APIs.
- Added `ThumbnailUpdateBadge`: tiny clock pill; compact relative text (`Now`, `2m`, `2h`, `2d`) and tap-to-toggle exact "Updated ..." time.
- Wired badge into Cameras list rows and Grid tiles only; Camera Detail live fallback remains unbadged.
- Grid tile keeps thumbnail/title navigation, with badge button outside the `NavigationLink` label to avoid nested controls.

Verify: `make test` green (77 tests). New tests cover cached/refresh snapshot timestamps and compact timestamp formatting.

## Previous Session — Liquid Glass design-system adoption

**Date**: 2026-06-05

Implemented roadmap `Next` item "iOS 26 Liquid Glass adoption":
- Added `RefGlassGroup` + shared availability-gated modifiers in `RefGlass.swift`.
- iOS 26+: cards/chips/media overlays/buttons use native `glassEffect`, `GlassEffectContainer`, `.glass`, and `.glassProminent`.
- Pre-iOS 26 fallback preserves existing elevated surfaces, capsules, black media overlays, and bordered buttons.
- Applied to `RefCard`, `RefChip`, `RefStateView`, Camera Detail live-failure overlay/retry, Event Detail clip controls/share/play controls, and grouped chip rows.
- Apple docs checked for current API shape: `glassEffect(_:in:)`, `GlassEffectContainer`, `.glass`, `.glassProminent`.

Verify: red compile run failed on missing shared glass wrappers; `make test` green after implementation (71 tests).

## Previous Session — physical-device product-test fixes

**Date**: 2026-06-05 — live HLS fallback + frozen thumbnails

1. User product-tested the new build on device and captured Camera Detail showing the latest snapshot behind a blocking raw AVPlayer error:
`HLS: The requested URL was not found on this server. [CoreMediaErrorDomain -12938]`.

Root cause:
- `StreamCoordinator` timed out WebRTC after 6s and auto-swapped to `HLSPlayer`.
- Camera Detail built that HLS player from `FrigateClient.hlsURL(camera:)` -> `/api/<camera>/master.m3u8`.
- Current Frigate live docs use WebRTC/MSE/jsmpeg for live; HLS playlists are VOD/recording endpoints. Project `decisions.md` already said HLS is not actually used for Frigate 0.14+ live view.

Fix:
- `StreamCoordinator` now supports no fallback player; it only swaps when an alternate is configured.
- Camera Detail wiring no longer constructs `HLSPlayer`; live camera path is WebRTC + snapshot fallback.
- Removed the misleading WebRTC/HLS toolbar toggle; mute remains.
- Failure overlay now says "Live Stream Unavailable" / "Showing the latest snapshot." instead of raw CoreMedia text, with the raw reason kept as an accessibility hint.

2. User then confirmed live is loading but Cameras/Grid thumbnails do not update.

Root cause:
- Cameras and Grid both use `RefThumbnail` -> `ThumbnailService`.
- `RefThumbnail` was polling, and `ThumbnailService.refresh` did make a new app-level request, but every request used identical `/api/<camera>/latest.jpg` with default URLSession cache policy.
- URLSession / reverse proxy / Frigate cache headers could return the same JPEG forever.

Fix:
- Thumbnail network fetches now use `.reloadIgnoringLocalCacheData` plus `Cache-Control: no-cache` and `Pragma: no-cache`.
- Forced refreshes append monotonic `_refrigate_thumb=<n>` query params so proxies treat each poll as a fresh URL.

Verify: `make test` green (69 tests). New tests cover no-fallback stream behavior and thumbnail cache-busting/no-cache requests.

## Previous Session — in-app credentials editor

**Date**: 2026-06-05

Implemented the first implementable roadmap `Next` item because active Plan was empty and remaining `Now` items are human-side setup/device verification:
- Settings -> Server now has `Update Credentials` for basic/jwt profiles; the old sign-out workaround copy is gone.
- New `CredentialEditorSheet` + `CredentialEditorViewModel`: preloads saved username only, requires a new password, verifies basic via `/api/config`, verifies Frigate login via `/api/login`, and saves to Keychain only after verification succeeds.
- Failed credential updates leave the previous keychain entry intact and surface "Credentials were rejected."
- `RootView` bumps `credentialRevision` on save and IDs the data tabs so captured clients/view models rebuild with fresh auth.
- Camera auth failure copy now points to Settings credential update.

Verify: `make test` green (65 tests).

## Previous Session — simulator drive + bug fix pass

**Date**: 2026-06-02 (later)

After the iPad-crash fix landed (bullet 13), the user asked for a full simulator drive and bug fix burn. Did both. Two new commits on `main`:

14. `build(ios): move DEVELOPMENT_TEAM to Local.xcconfig` — Team ID kept getting clobbered to "None" every time `make generate` ran without `DEVELOPMENT_TEAM` exported (which is every non-interactive shell — subagents, the commit agent, etc). The env-var line in `project.yml` (`DEVELOPMENT_TEAM: "${DEVELOPMENT_TEAM}"`) expanded to empty under those conditions. Replaced with a gitignored `ios/Local.xcconfig` file (contains the actual team ID) referenced from `project.yml`'s top-level `configFiles: Debug/Release: Local.xcconfig`. The pbxproj now writes `baseConfigurationReference = Local.xcconfig` and Xcode reads the team at build time. Every regen preserves the reference; the value never lives in git. Template at `ios/Local.xcconfig.template` documents the pattern for forks. A new feedback memory at `~/.claude/projects/-Users-tfinklea-git-refrigate/memory/feedback_team_id_xcconfig.md` records the rule so future sessions don't re-introduce the env-var form.

15. `fix(ios): polish pass from simulator drive — 4 bugs` — drove both iPhone + iPad sims against `demo.frigate.video`, hit 6 bugs (catalogued in the test report), fixed the 5 actionable ones in this commit (Bug #6 — score=0% — needs real-server data to confirm, deferred):
    - **Bug #3 (CRITICAL)** — tapping a camera/event on iPhone did nothing because `NavigationSplitView + Button { selected = $0 }` doesn't push to detail on compact width. Converted Cameras + Events to `List(selection:) + .tag(item)` with the binding owned by the parent — the same code drives compact-mode push and regular-mode column-detail update. The Grid tab uses LazyVGrid which has no selection binding; dropped its NavigationSplitView wrap entirely (which also resolved Bug #8 — the 3-column grid was being squashed into a ~330pt iPad sidebar) and switched to a plain NavigationStack + `NavigationLink(value:)` per `GridTile` + `.navigationDestination(for: Camera.self)`.
    - **Bug #1** — ConnectionScreen + SettingsScreen Forms spanned the full iPad width (~1000pt) with body text on a single 900pt line and 60% empty void below. Added `.frame(maxWidth: regular ? 640 : .infinity)` + outer `.frame(maxWidth: .infinity)` for centering, gated on `@Environment(\.horizontalSizeClass)`.
    - **Bug #7** — `EventDetailScreen`'s `ShareLink` lived in `.toolbar { ToolbarItem(placement: .topBarTrailing) }` which iOS 26's `.sidebarAdaptable` TabView consumed silently — the share button never rendered on iPad. Moved to `.overlay(alignment: .topTrailing)` on the snapshot ZStack with a black-pill icon button. Renders on both form factors; also more discoverable (you see exactly what you're sharing).
    - **Bug #5** — black video void with no UX feedback. WebRTC `VideoSurface` painted solid black under the Metal view, hiding everything until first decoded frame. Set the container, RTCMTLVideoView, HLS PlayerView, AVPlayerLayer, and placeholder UIView backgrounds to `.clear`, then layered `RefThumbnail(camera:, refreshInterval: 5)` behind `VideoSurface` in `CameraDetailScreen`'s ZStack. On hardware the snapshot is briefly visible during WebRTC negotiation (~500ms); on the simulator (which can't decode WebRTC H.264) it stays visible permanently. User always sees something useful instead of a black void.
    - **Bug #8** — folded into #3's Grid rework.

`make test` green (61+ tests) after every change. Simulator drive confirmed Bug #3 fix actually navigates and Bug #5 actually surfaces the snapshot.

## Previous Session Bullet 13 (iPad-crash fix earlier in this same date)

iPad crash fix + xcodegen scheme regression repair, in one commit on `main`:

13. `fix(ios): add NSMicrophoneUsageDescription + NSLocalNetworkUsageDescription; restore Refrigate scheme` — first physical-device launch on iPad terminated with `__abort_with_payload` from `signaling_thread` / `caulk.messenger.shared:high` because `RTCPeerConnectionFactory` initializes `AVAudioSession` for `playAndRecord` (it always does, even when every transceiver is `recvOnly`), and iOS aborts on first touch without a mic usage description. Added two privacy keys via `project.yml` `info.properties`: `NSMicrophoneUsageDescription` (the crash blocker) and `NSLocalNetworkUsageDescription` (proactive — `192.168.x` Frigate URLs would otherwise be silently blocked on iOS 14+). While verifying, discovered the host's `xcodegen` (2.45.4) no longer auto-generates a `Refrigate.xcscheme`, so `make test`'s `-scheme Refrigate` was failing post-regen (`make test` only worked while Xcode-created user-scheme persisted under `xcuserdata`, which `make clean`/regen wipes). Added an explicit `schemes:` block to `project.yml` so the scheme regenerates deterministically. `make test` green; `make notifier-test` green.

## Previous Session — Phase 2 UX polish (2026-05-30)

After M2 hardening (recorded below), Phase 2 UX polish landed in 2 commits on `main`:

11. `feat(ios): iPad sidebar + list-detail layout; friendly camera errors` — RootView gets `.tabViewStyle(.sidebarAdaptable)`; ConnectedCamerasList / ConnectedGrid / ConnectedEvents each become `NavigationSplitView` with placeholder `ContentUnavailableView` in the empty detail column. Events tab reconciles selected-vs-deepLink in a single `eventDetail` builder with a fresh-deep-link precedence rule. CamerasViewModel + GridScreen route errors through a new top-level `friendlyMessage(for:)` helper switching on FrigateError. Sign Out removed from CamerasListScreen toolbar (Settings still has it).

12. `feat(ios): Phase 2 UX — events states, share, retry affordances` — EventsListScreen + ConnectedEvents gain `isInitialLoading` and a `LoadMorePhase` enum (idle | loading | endReached | failed) so the footer doesn't spin forever and a failed page surfaces "Try Again"; the empty state distinguishes "no events" from "no matches for this filter". EventDetailScreen gains a toolbar ShareLink (image + preview) and a "Try Again" / "Show Snapshot" recovery in the failed clip branch. EventDetailLoader carries failure messages by case (notFound vs unauthorized vs transport) with a retry closure. RefStateView.Style.error now accepts an optional retry rendered via ContentUnavailableView's actions slot. ConnectionScreen URL footer expands with LAN + reverse-proxy examples; credentials step now shows the server URL above the fields and has an "Edit Server URL" button calling new `backToURLStep()`. SettingsScreen maps `authMode` raw enum to "Basic Auth" / "Frigate Login" / "None" instead of "Jwt"; the Sign Out section footer documents the credential-update workaround until the in-app editor ships.

## M2 Hardening (earlier this same session)

**Date**: 2026-05-30 (earlier)

Ran a multi-dimensional bug-sweep workflow over the whole project (wf_0e4a13b1-c3f, 7 finder agents × adversarial verification = 130 confirmed findings) then implemented the entire critical+high+reliability fix set in 8 commits before phone verification, per user-chosen scope ("All blockers + reliability fixes in one push, then phone, then UX").

Commits (all on `main`):
1. `fix(ios): split aps-environment per Debug/Release config` — **the critical TestFlight blocker**. Without it, Release builds got sandbox tokens but reported "production" to the notifier, so APNs returned BadDeviceToken on every push.
2. `fix(ios): tighten push state machine and NSE budget` — PushManager: persist only on authorization granted; surface deregister failures; new `retryIfPending()` wired to Settings onChange; openSettings CTA for `.denied`. PushRegistrationClient: 15s timeout + 2-attempt retry on transport. NSE: ephemeral session with explicit timeouts + downloadTask cancellation in `serviceExtensionTimeWillExpire`.
3. `fix(ios): cold-start deep-link safety` — moved deep-link consumer to RootView top-level; added 60s freshness window on NotificationRouter; `clearPending()` on sign-out; parse `launchOptions[.remoteNotification]` in AppDelegate.
4. `fix(ios): EventSync prune respects retention; Frigate query percent-encoded` — dropped the count-cap guard in `prune()` so retention always runs; rewrote `events()` query with URLComponents/URLQueryItem.
5. `fix(ios): stream lifecycle hardening` — RTCInitializeSSL once-per-process via static; teardown on receive failure; bridge generation guard via `chosen === self.active`; CameraDetailScreen retry button + `.refreshable`; VoiceOver labels on toolbar buttons; new `restart()` on view model.
6. `fix(notifier): harden HTTP server, APNs handling, Frigate client` — large notifier diff: explicit `http.Server` w/ timeouts + signal.NotifyContext graceful shutdown; `MaxBytesReader` + `DisallowUnknownFields` on /devices + per-IP rate limit (golang.org/x/time/rate, 10/min burst 5) + 300ms auth-failure sleep; new `/readyz` mirrors MQTT health. Pusher.Send now returns `apns.SendResult{StatusCode, ApnsID, Reason}` with context; 400 BadDeviceToken triggers opposite-environment retry + persisted correction via new `Store.UpdateEnvironment`. Frigate client: 15s timeout, encoding/json login, `url.PathEscape` on event IDs, singleflight on login, `io.LimitReader(5 MiB)` on snapshot body. Snapshot cache: constant-time nonce compare, 256-entry FIFO cap. SQLite opens with WAL + busy_timeout + foreign_keys. MQTT: ConnectionLostHandler + OnConnect logging.
7. `chore(notifier): HA add-on bootstrap and base image` — `run.sh` logs registration secret only on the boot that generates it; Dockerfile bumped `alpine:3.20`→`3.22`; DOCS.md documents rotation procedure, `/readyz`, the 429 rate-limit, and the auto-correcting APNs environment swap.
8. `test(notifier): cover hardened paths` — payload omits empty eventId; cache FIFO eviction; /readyz; MaxBytesReader; DisallowUnknownFields; per-IP rate limit.

Scope decisions (recorded in `.docs/ai/phases/m2-hardening-spec.md`):
- APNs env: split entitlement files per config (Recommended path).
- /snapshot auth: opaque event-ID + per-event nonce (already implemented in the snapshot cache; the verifier confirmed it after reading the code).
- Notifier refactor: the larger option — `context.Context` threaded through Pusher.Send and SnapshotFetcher.Snapshot; slog was already in place; errgroup not actually needed yet.
- Sequencing: all blockers + reliability fixes pre-phone.

## Build Status

- iOS: `xcodebuild test -project ios/Refrigate.xcodeproj -scheme Refrigate -destination 'platform=iOS Simulator,name=Refrigate-Test'` green (98 tests). Tests run from the repo root after `make generate` when new files are added. New entitlement files (`Refrigate.Debug.entitlements`, `Refrigate.Release.entitlements`) regenerate cleanly via xcodegen. `project.yml` now declares an explicit `schemes.Refrigate` block so the scheme regenerates from a clean state (host xcodegen 2.45.4 no longer auto-creates the app scheme on its own).
- Notifier: `make notifier-test` green; `go vet ./...` clean. New deps: `golang.org/x/time/rate` (per-IP limiter), `golang.org/x/sync/singleflight` (login dedup).
- Notifier image not rebuilt this session (no Docker daemon assumed); rebuild before deploy to pick up the alpine:3.22 base.
- The notifier and the push path are still **not yet exercised against real MQTT / real APNs / a real device** — verification is the remaining blocker.

## Known Limitations

- **Live stream fallback** — Camera Detail is now WebRTC + latest-snapshot fallback only. HLS is not a Frigate live endpoint; keep `HLSPlayer` for future recording/VOD playback only.
- **Event clip playback in the iOS Simulator** — unchanged: Simulator can't decode 2560×1920 H.264. The Event Detail screen's new "Show Snapshot" button is the in-app workaround. Real test still needs a physical device.

## Blockers

M2 is code-complete and hardened. Remaining is user-side setup:
- **Apple Developer portal**: enable Push Notifications + App Groups on the `dev.finklea.refrigate` App ID, create the App Group `group.dev.finklea.refrigate`, register the extension App ID `dev.finklea.refrigate.NotificationService`, and create an APNs `.p8` auth key.
- **Install the notifier add-on** in Home Assistant (add this repo as a custom add-on repository → install **Refrigate Notifier**), configure it, and expose its port 8080 through nginx at e.g. `frig.finklea.ninja/notifier/`.
- Then verify end-to-end via a TestFlight build on a physical device: enable notifications in Settings, confirm a real Frigate alert pushes with the snapshot, and that tapping it opens Event Detail.

## Open Questions

- Verify event clip playback on a physical device.
- Re-test same physical-device Camera Detail path: no raw HLS/CoreMedia overlay; if WebRTC still doesn't reach live frames, capture WebRTC logs/candidate/codec details.
- Re-test Cameras + Grid thumbnails on physical device: thumbnails should visibly update on their polling intervals (10s list, 5s grid).
- End-to-end M2 verification (above) — once portal + notifier deployment are done.
- Remaining post-phone work: see roadmap "Next".

## Notifier notes

- Module `refrigate-notifier` under `notifier/`. Run tests with `make notifier-test` (needs `go` on PATH — installed at `/opt/homebrew/bin/go`).
- Pure-Go SQLite (`modernc.org/sqlite`); `CGO_ENABLED=0`. WAL + `busy_timeout=5000` + `foreign_keys=on` enabled at open.
- Deps: `eclipse/paho.mqtt.golang`, `sideshow/apns2`, `modernc.org/sqlite`, `golang.org/x/time/rate`, `golang.org/x/sync`.
- HTTP server is `*http.Server` with explicit timeouts + `signal.NotifyContext` graceful shutdown. POST/DELETE /devices are rate-limited per IP (10 req/min, burst 5), bodies capped at 4 KiB, unknown JSON fields rejected. GET /readyz reports MQTT connectedness; GET /healthz is liveness.
- APNs dispatcher: on 410 deletes the token; on 400 BadDeviceToken retries the opposite environment and persists the correction; logs every push with apns-id + status + reason.
- Snapshot cache: 10-minute TTL + 256-entry FIFO cap; per-entry random 128-bit nonce; constant-time compare on Get.
- Frigate client: 15s HTTP timeout; login body marshaled via encoding/json (so non-ASCII passwords work); singleflight collapses concurrent logins; event IDs URL-escaped; snapshot body capped at 5 MiB.

## Plan 2B (iOS push) notes

- `PushManager.enableNotifications()` requests authorization **before** persisting `notificationsEnabled = true`; on `.denied`, SettingsScreen surfaces an "Open Settings" button that deep-links into iOS Settings.
- `PushManager.syncIfEnabled()` reads `notificationSettings()` first and corrects the persisted enabled flag if iOS revoked authorization out of band.
- `PushManager.retryIfPending()` is called from SettingsScreen `onChange` handlers so a URL/secret edit retries registration without re-toggling.
- `PushManager.deregister()` surfaces transport failures via `.failed(...)` instead of swallowing them.
- `PushRegistrationClient`: 15s timeoutInterval + 2-attempt retry (500ms / 1s) on transport.
- `NotificationService` (NSE): ephemeral session with 15s request / 20s resource timeouts; downloadTask stored so `serviceExtensionTimeWillExpire` can cancel and deliver bestAttemptContent.
- `NotificationRouter` has `pendingAt` + 60s freshness window + `clearPending()`; `RootView` mounts the deep-link consumer at the top level and gates consumption on `profileStore.active != nil`. `AppDelegate.didFinishLaunchingWithOptions` parses `launchOptions[.remoteNotification]` for cold-launch taps.
- Entitlement split: `Refrigate.Debug.entitlements` (aps-environment=development) and `Refrigate.Release.entitlements` (production), wired via `project.yml` `settings.configs.{Debug,Release}.CODE_SIGN_ENTITLEMENTS`.
- The notifier registration secret lives in the Keychain (`service: dev.finklea.refrigate.notifier`); the notifier URL + enabled flag live in the `group.dev.finklea.refrigate` UserDefaults suite.

## idb available

`idb` (Facebook iOS Debug Bridge) is installed and working — reinstalled under Python 3.13 via `pipx reinstall fb-idb --python /opt/homebrew/bin/python3.13`. Usable for driving the simulator.

## Plan 1C Deviations

- `#Predicate` macro + `SortDescriptor` key paths over the non-Sendable `CachedEvent` `@Model` class trip Swift 6 strict concurrency. `EventsListScreen` uses a bare `@Query` (fetch-all) and filters/sorts in a computed property; `EventSyncService.prune` sorts in-memory. The prune cap (≤1000 rows) keeps in-memory filtering cheap.
- `prune` semantics: an event is kept only if within the `maxEvents` most-recent AND newer than the retention window — dropped if outside *either*. (As of 2026-05-30, the early count-cap guard was removed so the retention sweep always runs, even when total count is below the cap.)
- `EventFilter` is `Hashable` (not just `Equatable`) so SwiftUI's `.id(filter)` can force a re-fetch when the filter changes.
