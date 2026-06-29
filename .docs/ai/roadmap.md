# Roadmap

> Durable goals and milestones. Updated when scope changes, not every session.

## Vision

A first-class native iOS/iPadOS client for self-hosted Frigate NVR with rich push notifications and
Scrypted/UniFi-grade reliability + UI polish on the core NVR loop.

## v1.0 "Daily Driver, Verified" — Definition of Done

Full plan: **`.docs/ai/phases/v1-readiness-spec.md`** (authored 2026-06-13 from a 13-agent review).
v1 = the four-part core loop **proven on real hardware against the owner's authenticated server**,
not the demo/simulator/roadmap claims:

1. **Live** — real decoded frame in ~2s, audio on unmute, auto-recover or clear failed+Retry
   (LAN-only for v1; off-LAN live is descoped).
2. **Events/Review** — correct score+label+snapshot, filters from real tracked labels, live-updating
   feed, playable clip, delete-false-positive + durable clip save.
3. **Recordings/Timeline** — true `/vod` scrub into recorded footage (REQUIRED for parity).
4. **Notifications** — end-to-end on real MQTT + real APNs (sandbox AND production), thumbnail on
   delayed open, tap deep-links, no dropped alerts.

Plus fullscreen/landscape/zoom, https-default + ATS, sign-out cleanup, version single-source + CI,
and the TestFlight/App-Store release gate (REQUIRED — distribution target = App Store).

**Owner decisions (2026-06-13):** recordings scrub = required · distribution = TestFlight/App Store
· off-LAN live = LAN-only · breadth (live wall / two-way audio / PTZ / face-LPR) = post-v1.

## Road to v1 (7 phases — all required)

### Now — Phase 0 + 1
- [x] **Recorded playback + scrubber arc [done 2026-06-27, builds 15–26, branch `cold-start-thumbnail-cache`]**
  — recorded `/vod` playback WORKS on device (root cause was a Frigate 503 on huge ranges → bounded ~2h
  window; + AVPlayer HLS Authorization-header auth; decisions.md [2026-06-27]). Model B fixed-center
  drag-to-scrub scrubber (owner pick, hdeck `20260624-timeline-bar`). **Scrub preview** shipped (build 26)
  — low-res motion preview while dragging (Frigate `preview.mp4`). Cold-start cache (experimental, flag OFF).
  Off-main thumbnail decode; PushManager protocol-seam tests; notifier doc fixes.
- [x] **Scrub preview polished [builds 26–30]** — works on device; full-width fill (build 28); mute now
  applies to recorded playback too (build 28); reverted build-29 timeline-window scaling (wrong "zoom" +
  slowed preview.mp4 / 2h→3h, reverted 67cbb54). **Shared pinch-zoom across live/recorded/preview** (build 30).
- [x] **Zoom-to-fill [done builds 30–32]** — pinch-zoom carries across live/recorded/preview (build 30);
  owner picked "fill when zoomed" (build 31), then softened: ZoomableContainer now scales `.fit` content to a
  geometry-derived `coverScale` (smooth, no fit→fill snap) + double-tap eases to exactly fill ↔ full frame (build 32).
- [x] **Camera groups filter [done builds 33–34]** — decode `camera_groups` from /api/config → `CameraGroup`;
  iPhone `SignalCamerasScreen` chip bar (build 33) + iPad `iPadCamerasSplitView` toolbar menu (build 34), both
  filtering by group and sharing the persisted selection (AppStorage `camerasSelectedGroup`, stale→All). +2 decode tests.
- [ ] **Frigate-style EXPANDABLE VERTICAL timeline [queued, owner request]** — drag the bottom bar UP to
  expand into a full vertical scrubbing timeline (fixed playhead line, minute ticks, zoom) like Frigate's.
  Mock the interaction (hdeck) first, then build. Gated behind: scrub preview validated.
- [ ] **Branch hygiene** — cherry-pick general fixes (off-main decode c4e4752, Model B scrubber,
  recorded-playback fixes, scrub preview) onto base `in-app-credentials-editor`; user `git push origin main`
  (notifier → HA default branch). thumbnail-rewind 13ce35d + notifier docs 8211383 already on base.
- [x] **Phase 5 upload — TestFlight [done 2026-06-16]** — **0.3.0 / build 3** uploaded to App Store
  Connect (includes Signal redesign + iPad fixes f775a87). Run `scripts/ios-testflight.sh` for future
  releases (bumps build, tests, archives, uploads, commits).
  <!-- CLI upload NOW WORKS — the "Failed to Use Accounts" failure was just missing auth-key flags.
  Fix: pass -authenticationKeyPath/-authenticationKeyID/-authenticationKeyIssuerID with the
  ACCOUNT-LEVEL ASC key (~/.appstoreconnect/AuthKey_J79935N6P6.p8, issuer fe27785a-…, shared with
  tesela/simmersmith/hermes-voice) + ExportOptions.plist (destination=upload, method
  app-store-connect, team K7CBQW6MPG). Organizer GUI no longer needed. Build 1 was REJECTED
  (ITMS-90683 missing NSCameraUsageDescription, fixed b01d0ec); build 2 never shipped; build 3 is the
  live one. Benign WebRTC-dSYM upload-symbols warning every upload — ignore. TestFlight-beta-only: do
  NOT promote to public App-Store review until on-device verify. -->
- [x] **UI/UX/IA redesign — Unified Timeline "Signal × Track" [done 2026-06-15, design stage]** —
  SwiftUI implementation under `ios/Refrigate/Features/Timeline/` (decisions.md [2026-06-15 Signal]).
  iPhone + iPad, mock-driven + `#Preview`s dark/light, Timeline wired as default tab, events-only
  degraded path live. Builds green; suite passes. <!-- NOT device-visual-verified yet. macOS + live
  clip playback/delete in the new screens deferred (old Events tab kept for the working clip flow). -->
- [x] **Signal redesign feature round [2026-06-15]** — Timeline filter (type + camera sheet);
  real snapshots (`SignalSnapshot`, gradient fallback); clip playback (`SignalClipPlayerView` reusing
  `ClipPlayer`); delete + failure alert; 20s foreground poll + skeleton; permanent DEBUG gallery
  harness; `TimelineFilterTests`. Sim-verified; decisions.md [2026-06-15 feature round].
- [x] **Cameras tab → Signal gallery [2026-06-15]** — `SignalCamerasContainer` (live data, real
  snapshots, tap→live `CameraDetailScreen`, deep-link preserved); old `ConnectedCameras` removed.
  Reviewed: no high/med issues. <!-- live snapshots/nav need a server — on-device verify. -->
- [x] **Settings → Signal language [2026-06-15]** — `SignalSettingsScreen` drop-in reskin (dark
  List, mono headers/values), all actions preserved; sim-verified dark+light. **All 3 tabs
  (Timeline/Cameras/Settings) now redesigned.**
- [x] **Retired old Events tab [2026-06-15]** — Unified Timeline replaces it; app now the redesign's
  3-tab IA (Timeline/Cameras/Settings). New detail has share parity (snapshot + clip ShareLink);
  event-id deep-links fetch via `TimelineViewModel.event(byID:)` → new detail. Sim-verified
  (detail + 3-tab launch smoke); deep-link fetch + real share need a server.
- [x] **Signal redesign follow-ons [mostly done]** — iPad filter chips unified (pt1); Dynamic Type +
  snapshot refresh (pt2); full `/vod` scrubber shipped (Phase 6); iPad sidebar camera list shipped
  (2bcdc44). Remaining: iPad viewer Phase 2 + macOS (deferred).
- [x] **Timeline UX round 2 — owner feedback [2026-06-16]** — (1) **zoomable bottom scrubber**
  (0341ce0): configurable window (default 2h in Settings) replacing the full-day strip; pinch/drag/tap
  + 1h/2h/6h/Day chips + Now; renders windowed from pre-merged spans. (2) **live strip → camera
  filter** (0341ce0): tap a tile to filter the list; active cameras first + amber dot. (3) **camera
  reorder + grid density** (990c910): ⌗ cycles 1/2/3 columns, ⇅ reorder sheet, both persisted to
  @AppStorage. decisions.md [2026-06-16 Timeline UX round 2]. <!-- follow-up: apply saved camera
  order to the iPad split-view sidebar too (currently iPhone grid only). -->
- [ ] **Bug bash + arch review remediation [2026-06-19]** — 149-agent audit (`.docs/ai/phases/bug-bash-2026-06-19-report.md`,
  hdeck `refrigate/20260619-bug-bash`): 62 confirmed bugs (0 crit/high, 10 med, 27 low, 25 nit) + 50 arch findings (14 high).
  Prioritized roadmap P1–P13. **Foundations DONE 2026-06-19:**
  - [x] **P1 — ConnectedSession composition root** (commit ddbc376) — graph built once per profile+credentialRevision, shared by all tabs.
  - [x] **P2 — delete dead camera-detail-timeline slice** (~1000 LOC, commit 7a21761; offloaded pi/gpt-5.5).
  - [x] **P3 — unify auth ingress** — CameraScrubberViewModel recordings via `interceptor.execute`; interceptor threaded into CameraDetailScreen.
  - [x] **P4 — notifier MQTT decouple** + dedup-after-send + snapshot-fail-text-only + XFF rate-limit (commit 3f3a7ca; offloaded pi/gpt-5.5, 5/5). **Needs a separate notifier redeploy — NOT in the iOS build.**
  - [x] **Correctness batch** (f989b03): P7 dropped recorded seek (RecordedPlayer `initialSeek`); scrubber tap-after-pinch latch; `delete()` clears `footageEvents` tick; foreground poll gated on scenePhase (no background polling); event-detail real day label (was hardcoded "Today").
  - [x] **CameraDetailViewModel retain cycle** (3192139) — weak-self in the stream-observation Task.
  - [x] **P5 — RESOLVED by removal [2026-06-20]** — the cache's only reader was deleted in P2; deleted the whole write-only SwiftData stack. decisions.md [2026-06-20].
  - [x] **P6 reverse-proxy subpath [2026-06-20, 2e188e3]** — shared `resolveFrigateURL` preserves the base path across performRaw + all FrigateClient URL builders + FrigateAuth.detect; +7 SubpathURLTests; FrigateAuth 200-undecodable→throw. (webrtcURL ws:// + 401-without-Basic→jwt = documented follow-ups.)
  - [x] **Streaming safe subset [2026-06-20, a1f4af1]** — deleted dead HLSPlayer; bounded WebRTC ICE-candidate Task; deinit audio-leak safety net.
  - [x] **CamerasDataSource detail-VM cache [2026-06-20, 15636e4]** — no more live-stream rebuild under the user on nav re-eval.
  - [x] **Audio category [2026-06-21, 18c0b75]** — recorded HLS + event clips now use `.playback`/`.moviePlayback`; live `.playAndRecord` restored on return-to-live AND disappear-while-recorded (clip player restores on stop). +3 configurator tests. **DEVICE-VERIFY** recorded-audio fidelity + that live audio still works. (recorded-mute affordance still deferred.)
  - [x] **StreamCoordinator state-channel reset [2026-06-21, d890f25]** — recreates the single-consumer `states` per start(); fixed the 3 tests that read `states` before start(). Device-verify live restart.
  - [ ] **Remaining — needs real-server/device work:**
    - **FrigateAuth 401/403-without-Basic** — needs real-server knowledge to distinguish Frigate-JWT from an auth-proxy 401.
    - **webrtcURL subpath** — the go2rtc ws:// endpoint still drops a reverse-proxy base path (deferred from P6).
  - [ ] **Polish (safe, low value):** recorded-mute affordance; CamerasDataSource transient-refresh-error UI; scrubber playhead-at-0 (`showsPlayhead` flag); the 25 nits.
  - [ ] **Remaining — safe, just deferred for time (good pi/glm-5.2 offload candidates):**
    - PushManager concurrency guard + empty-secret short-circuit; NSE SSRF guard + deliver() race; EventClipPlayer export-cancel on stop(); CamerasDataSource refresh-error surfacing; detailViewModel per-nav re-alloc (cache the VM); playhead-at-fraction-0 (needs a model `showsPlayhead` flag); the 25 nits.
  - [x] **Arch follow-ups (mostly done):** EventSyncService/CachedEvent write path → removed (P5); dead HLSPlayer + StreamCoordinator fallback → removed (a1f4af1); **TimelineViewModel tests → DONE [2026-06-21, 9e12d41] (15 tests)**; ThumbnailService cache/liveness cap → done (nit sweep).
    - [ ] Still open: unify Ref*/Signal* design vocab; event-feed pagination + per-camera scoping (50-cap, no paging); a GLOBAL thumbnail-polling concurrency cap (per-dict size cap done, but N visible tiles still each poll independently).
- [ ] **PushManager unit tests [senior, M] — blueprint ready** (Phase 3 tail). PushManager is
  system-coupled (UNUserNotificationCenter.current(), UIApplication.shared, fire-and-forget `Task`).
  Approach (verified against the code): add narrow `@MainActor` protocol seams —
  `NotificationAuthorityProviding` (`requestAuthorization`, `currentAuthorizationStatus()` returning
  the SCALAR `UNAuthorizationStatus`, NOT `UNNotificationSettings` which has no public init),
  `RemoteNotificationRegistrar` (`registerForRemoteNotifications()`), and protocol-ize NotifierSettings
  + PushRegistrationClient; inject all four via defaulted init args (prod call sites unchanged). Make
  the fire-and-forget `Task` awaitable via a stored `private(set) var registrationTask: Task<Void,Never>?`.
  Mirror the existing `MockHTTPSession`/`StubPlayer` test idioms. Test: enable granted/denied/throws,
  syncIfEnabled revoked-out-of-band flag-correction, handleDeviceToken hex+register, retryIfPending
  guards, deregister success/unauthorized/transport. Verify: `xcodebuild test ... -only-testing
  RefrigateTests/PushManagerTests`. (Low user-value tail; invasive to working push code — schedule
  deliberately.)
- [x] **Cameras-header icons wired [2026-06-16, 990c910]** — the ⌗/⇅ icons now drive grid density +
  reorder (were dead placeholders).
- [x] **Big pinch-zoomable live view [2026-06-17, bd3e4de]** — camera detail opens on Live (was
  recorded Timeline) with a full-bleed, width-filling, pinch/double-tap-zoomable 16:9 surface (Apple
  Home style; reuses `ZoomableContainer`); Status metadata moved under the Timeline tab. Owner
  on-device verify (live image + zoom are device-only). decisions.md [2026-06-17 Live camera view].
- [x] **Camera detail → unified Apple-Home surface [2026-06-18]** — owner picked **option B** (hdeck
  `refrigate/20260618-camera-detail-layout`). Tabs removed; live-by-default + always-present bottom
  `ZoomableScrubber`; scrub into the past → recorded HLS in the main surface (reuses `RecordedPlayer`
  + shared `RecordedPlayerLayer`; new `CameraScrubberViewModel`); LIVE pill + play/pause return/control;
  "updated Ns ago" badge restored (`ThumbnailUpdateBadge`, was orphaned). Build green, 134 tests.
  **Device-only** verify (WebRTC + HLS need the server). decisions.md [2026-06-18]. Fast-follows ↓.
  - [ ] **Event ticks on the camera-detail strip** — currently `events: []` (footage cells + playhead
    only); wire the camera's day events → orange ticks like the Timeline strip. [junior, S]
  - [ ] **Delete dead `CameraTimelineScreen` tree** — now unreferenced (CameraTimelineScreen +
    CameraTimelineViewModel + TimelinePreviewHero/LaneView/preview player). Keep the preview/scope
    *types* in CameraTimelineModels (still tested + used). [junior, M]
  - [ ] **Recorded-audio mute parity** — the live mute toggle doesn't gate recorded HLS audio. [junior, S]
- [x] **Cameras-grid thumbnails faster + "updated" chip [2026-06-18]** — owner (build 6): grid thumbs
  slow + no last-updated chip. `SignalSnapshot` gained `lastUpdatedAt` + `maxHeight` (`latest.jpg?h=`);
  live tiles refresh 10s→5s, **cache-bust the initial load** (kills stale URLCache frame), and fetch
  **downscaled** frames (cards 540 / small 240) — faster + lighter. Non-interactive `ThumbnailUpdateBadge`
  chip on grid cards. Adversarially verified (3-lens workflow, 0 correctness bugs). Build green, 134 tests.
  **Device-verified** (real snapshots need the server). decisions.md [2026-06-18 Cameras-grid].
- [x] **Redesign cleanup [2026-06-15]** — removed orphaned old Cameras browser, old Settings, and
  old Events-tab screens (`EventsListScreen`/`EventRow`/`EventDetailScreen`/`EventDetailLoader`/
  `EventFilterSheet`/`EventFilter` + `EventFilterTests`); extracted `friendlyMessage`. **KEPT the
  SwiftData layer** (`CachedEvent`/`EventStore`/`EventSyncService`) — `CameraTimelineScreen`
  `@Query`s it; fixed the resulting empty-markers regression (Timeline now writes the cache).
  decisions.md [2026-06-15 cleanup]. Minor leftover: `ClipPlayerView` in `VideoControls.swift`.
- [x] **Redesign polish pt1 [2026-06-15]** — unified iPad filter chips with `TimelineFilter`;
  camera-tile snapshot refresh (`SignalSnapshot.refreshInterval`, cache-busted, live tiles ~10s);
  removed orphaned `ClipPlayerView`.
- [x] **Redesign polish pt2 [2026-06-15]** — Dynamic Type (UIFontMetrics-scaled `signal`/`signalMono`
  tokens, 1.6× cap; sim-verified at accessibility-extra-large) + live-glance strip real snapshots
  (`LiveGlanceTile` → `SignalSnapshot`, threaded `cameraSnapshotURL`).
- [x] **iPad fixes from owner feedback [2026-06-16, f775a87]** — camera tiles were thin strips
  (fixed 86pt height → 16:9 aspect + size-class adaptive grid); bottom timeline scrubber did nothing
  on tap (added tap/drag-to-seek → opens the recorded player at that time).
- [x] **Multi-model bug hunt + fixes [2026-06-16, 37d1d88]** — 5-model adversarial review
  (sonnet/haiku + pi qwen3.7-max/minimax-m3/kimi-k2.7-code) of the redesign + Phase 6; fixed a
  same-day gesture-shadowing regression (recorded drag was dead), the sticky recordings-probe gate
  (frozen/blank scrubber), togglePlayPause in non-playable states, playhead-during-playback, +5 more.
  Scorecard updated (`~/.claude/model-scorecard.md`).
- [x] **Honest iPad Timeline viewer — Phase 1 [2026-06-16, 537c2ef]** — killed the placeholder
  (fake gradient/play-icon, decorative transport, hardcoded "1:52 PM"): real focused-camera snapshot
  glance + "LIVE" pill + "Open <camera> live" button → the proven CameraDetailScreen.
- [ ] **iPad Timeline viewer — Phase 2 [senior, deferred]** — live WebRTC in-place + recorded `/vod`
  in-place when scrubbing (blueprint exists; device-only verify). Phase 1 is the honest interim.
- [~] **Redesign polish pt3 — iPad sidebar camera list [senior, in progress 2026-06-16]** — custom
  `NavigationSplitView` (the auto `.sidebarAdaptable` only shows tab destinations). Building on
  `SignalCamerasContainer`/`CameraStatus`. <!-- do in MAIN tree; worktree isolation branched from a
  pre-redesign base and produced unmergeable work (decisions.md [2026-06-16 worktree base]). -->
- [ ] **Bigger deferred** — macOS target. (Phase 6 `/vod` footage scrubber SHIPPED — the
  "Recordings unavailable" banner now correctly appears only when the server truly has no recordings.)
- [ ] **Phase 0 — Ground-truth verification [M]** — fold in prereq fixes FIRST (event score decode
  `FrigateEvent.swift:49`, filter labels from `trackedObjects` `RootView.swift:187`, https-default +
  ATS `ConnectionViewModel.swift:97`), then smoke the push pipeline *exercising real failure modes*
  (delayed open / motion-only / empty-detections, sandbox + production), on-device WebRTC
  decoded-frame + audio-on-unmute (LAN), and authenticated Camera Detail Timeline. Log every failure
  as a located task here.
- [x] **Phase 1 — Live-view reliability hardening [L]** (2026-06-13) — first-frame-gated `.playing`
  (`didChangeVideoSize` latch); unified `RTCPeerConnectionState` observer (`.failed` immediate,
  `.disconnected` 5s grace); fallback-independent negotiation deadline; `RTCAudioSession`
  activate-on-unmute / deactivate-on-teardown; scenePhase teardown (background round-trip only);
  generation-guarded bounded auto-reconnect. Coordinator unit-tested (11 tests); player
  compile-verified + 2× adversarial review (caught a reconnect-killing blocker + 6 majors).
  **Device-manual-verify pending** (simulator can't decode H.264 / exercise ICE).

### Next — Phase 2 + 3 + 4
- [x] **Phase 2 — Events correctness + management + ergonomics [L]** (2026-06-13) — 15s foreground
  poll (tab-gated, cursor-neutral, delete-tombstoned); fullscreen/landscape/pinch-zoom for live
  (fullScreenCover + ZoomableContainer) and clip (AVPlayerViewController); delete-false-positive
  (server-source-of-truth + best-effort local + confirm); durable clip share (age-out caches dir).
  Client/store unit-tested (+2); adversarial diff review caught + fixed 4 root causes (delete
  ordering, dead PiP, poll cursor/tab/resurrect, share-file race). **default-to-Live DEFERRED** —
  contradicts the 2026-06-06 owner Timeline-first preference (see decisions.md).
- [x] **Phase 3 — Notification reliability + delivery semantics [L]** (2026-06-13) — at-least-once
  MQTT (stable ClientID + `CleanSession(false)` + `ResumeSubs` + QoS1 + bounded reconnect); bounded
  snapshot-fetch timeout + concurrent fan-out; thread-id grouping + CollapseID + expiration; snapshots
  persisted to SQLite (24h TTL, survives restart); empty-detection alert → camera deep-link (iOS);
  APNs Send-routing extracted + tested. Notifier fully unit-tested (`-race`, vet); iOS router tested.
  *Tail (deferred, low-value): PushManager tests (needs protocol-seam refactor), MQTT-glue test,
  real-broker reconnect smoke.*
- [x] **Phase 4 — UX consistency + release-independent fixes [M]** (2026-06-14) — sign-out clears the
  Frigate cookie (host-based, tested) + best-effort deregister; global `.tint(refAccent)`; version
  single-sourced from `$(MARKETING_VERSION)`/`$(CURRENT_PROJECT_VERSION)` for app AND extension
  (bumped 0.3.0; adversarial review caught + fixed an app/extension version mismatch that App Store
  upload rejects); GitHub Actions CI (Linux notifier + macOS iOS, verified against current runner
  images). *Cameras→NavigationSplitView deferred — grid layouts don't fit a sidebar (see decisions).*

### Later — Phase 5 + 6 (sequenced last, still v1)
- [x] **Phase 5 — TestFlight/App-Store ceremony [M]** *(code done 2026-06-14, commits 65dd113 +
  c9d6408)* — PrivacyInfo.xcprivacy (audited required-reason APIs); ITSAppUsesNonExemptEncryption=false;
  Keychain `.whenUnlockedThisDeviceOnly` (both stores; NSE verified not to read keychain);
  orientations + `.appex` CFBundleDisplayName (upload-validation fixes). Archive built + validated.
  <!-- PENDING owner upload — see Now -->
- [x] **Phase 6 — Continuous-recordings timeline [XL]** *(implemented 2026-06-15, commits cf165e0 →
  74c279e)* — `RecordingSegment` + `recordings()`/`recordingVODURL()`/`recordingClipURL()`;
  `FootageScrubberBuilder` (merge spans → scrubber cells, unit-tested); `TimelineViewModel` detects
  recordings (multi-camera probe, no-latch) → flips out of "Recordings unavailable" + real footage
  cells; `RecordedPlayer` (HLS `/vod`, cookie-attach, seek) + `SignalRecordedScrubberScreen`
  (drag-to-seek) reached via Event Detail "Timeline". Adversarially reviewed (13 findings fixed).
  decisions.md [2026-06-15 Phase 6]. **Recorded playback/scrub needs the live server — owner
  on-device verify is the last gate.** <!-- Polish follow-ups: cross-camera bottom-bar uses ONE
  representative camera's footage (per-camera Scrubber is accurate); cookie is init-only (no
  mid-playback JWT refresh); "Latest" = recorded tail at load, not true-live. -->

## Post-v1 — NVR Parity Feature Roadmap (product plan 2026-06-28)

Gap analysis vs **Frigate UI · Scrypted NVR · Unifi Protect**. Refrigate is a FRIGATE
client, so the menu is bounded by Frigate's API — HomeKit Secure Video, native
multi-user sharing, and cloud accounts are OUT (wrong backend). Tiered by value ×
feasibility. **Version-gated items note the minimum Frigate version — confirm against
the live `/api/config` `version` before scoping.** Owner approved planning all of
these (2026-06-28); starting with the multi-camera wall.

### Tier 1 — build next (high value, feasible, on-brand)

- [x] **Multi-camera live wall — v1 done [build 35]** — `tier_floor: lead` · `complexity: L`
  - Per-tile live WebRTC (owner-picked over birdseye), as a **"Live" toggle on the Cameras grid** (not a new
    screen): `LiveWallTile` reuses `WebRTCPlayer`/`StreamCoordinator`; each tile owns its OWN VM (no shared
    player UIView); live only while on-screen (LazyVGrid + start/stop-on-appear) → concurrent decoders bounded
    to visible. Snapshot behind during negotiate; tap → `CameraDetailScreen`; mode persisted; honors group filter.
  - **Follow-ups:** explicit concurrency cap if many high-res tiles strain a device; birdseye as an "everything"
    tile; iPad split-view wall (currently iPhone/compact grid only); stop wall streams when a detail is pushed.
  - Verify: build + 161 tests green; on-device feel (live needs the server).

- [x] **Review feed — v1 done [build 37]** — `tier_floor: lead` · `complexity: L` · Frigate 0.14+
  - New "Review" tab (owner-picked IA). `ReviewItem` + `FrigateClient.review`/`markReviewed`/`reviewThumbnailURL`
    (verified vs Frigate source); `SignalReviewContainer` + `SignalReviewScreen` — day-grouped, ALERT/DETECT
    badges, detection thumbnail, labels, unreviewed dot, pull-to-refresh, long-press mark-reviewed (optimistic).
    Tap → `CameraDetailScreen(initialRecordedDate:)` opens recorded at the moment. +3 decode tests.
  - **Follow-ups:** severity/unreviewed filter; iPad layout; preview.gif thumbnails; graceful pre-0.14 → `/api/events`.
  - Verify: build + 163 tests; on-device (needs Frigate 0.14+).

- [ ] **Picture-in-Picture + landscape** — `tier_floor: senior` · `complexity: M`
  - Scope: PiP for recorded playback (AVPlayer PiP) + fuller landscape; live PiP if feasible.
  - Files: `RecordedPlayer`/`RecordedPlayerLayer` (`AVPictureInPictureController`), `CameraDetailScreen`.
  - Acceptance: recorded playback continues in PiP when leaving the screen/backgrounding; landscape fills.
  - Verify: build + on-device.

- [ ] **Two-way talk / doorbell** — `tier_floor: lead` · `complexity: L`
  - Scope: send mic audio to a speaker-capable camera/doorbell via go2rtc WebRTC; doorbell-ring handling.
  - Files: `WebRTCPlayer`/`StreamCoordinator` (add send-audio track + mic capture + permission), CameraDetail talk button.
  - Acceptance: hold-to-talk sends audio to a speaker camera; mic permission handled; no-op on cameras without a speaker.
  - Verify: on-device (needs a speaker-capable camera).

- [ ] **Custom-range export** — `tier_floor: senior` · `complexity: M`
  - Scope: export an arbitrary scrubber time range to mp4 via Frigate `/api/export` (the "give footage to police" flow).
  - Files: `FrigateClient` export endpoint, scrubber range-selection UI + share sheet.
  - Acceptance: pick start/end on the scrubber → request export → share/save the mp4.
  - Verify: build + on-device.

### Tier 2 — strong, more effort or version-gated

- [ ] **Semantic / smart search** — `complexity: M` · Frigate 0.14+. Search events by description/embedding.
- [ ] **Face recognition + license-plate surfacing** — `complexity: M` · Frigate 0.15+. Show/filter recognized faces & plates in the feed.
- [ ] **PTZ controls** — `complexity: M`. Pan/tilt/zoom + presets for ONVIF/PTZ cameras (via go2rtc/Frigate).
- [ ] **Detection-zone overlay** — `complexity: M`. Draw Frigate's configured zones over live/recorded (read-only viz from config).
- [ ] **System / health view** — `complexity: M`. Detector fps, storage, GPU, per-camera fps from the Frigate stats API.
- [ ] **iOS widgets + Live Activities** — `complexity: L`. Snapshot widgets; doorbell-ring / recent-detection Live Activity.
- [ ] **Notification actions + per-camera filtering + critical alerts** — `complexity: M`. (Folded in from the old Phase 2.1 backlog.)

### Tier 3 — ecosystem polish / stretch

- [ ] Apple Watch app (recent events + snapshots) — `complexity: L`.
- [ ] Siri / App Intents ("show the front door") — `complexity: M`.
- [ ] Audio-event surfacing (Frigate audio detection) — `complexity: S`.
- [ ] StandBy snapshot mode — `complexity: S`.
- [ ] Camera controls via MQTT (recording mode, detect on/off, floodlight/siren) — `complexity: M` · needs MQTT/config write.
- [ ] Off-LAN live (TURN/ICE story) — `complexity: L` · only if remote live becomes a need.

### Out of scope (wrong backend, not Frigate)
HomeKit Secure Video · native multi-user sharing / guest access · cloud accounts.
Native config *editing* (masks/zones/camera groups) — Frigate is the source of truth; we mirror, not edit (owner decision 2026-06-28).

## Milestones

### M1: v0.1 "Daily Driver" — DONE (tagged v0.1, 2026-05-20)
Phases 1A + 1B + 1C — connect, live view, events feed.

### M2: v0.2 "Notifications" — CODE-COMPLETE, UNVERIFIED
Notifier relay + rich APNs + deep-links, hardened. **Never verified on real MQTT/APNs/device** — this
verification is folded into v1 Phase 0, not a separate milestone.

### M3: v1.0 "Daily Driver, Verified" — IN PROGRESS
The 7-phase plan above. Core NVR loop proven on real hardware + recordings scrub + App Store release.

## Completed (pre-v1 history)
- [x] M1 + v0.1 tagged (2026-05-20); M2 notifier + iOS push code-complete + hardened (2026-05-30)
- [x] HA add-on packaging; Phase 2 UX polish; in-app credentials editor; iOS 26 Liquid Glass adoption
- [x] iPad privacy-crash fix + explicit scheme (2026-06-02); DEVELOPMENT_TEAM → gitignored
  Local.xcconfig (2026-06-02); sim-drive polish pass — nav/iPad widths/snapshot fallback (2026-06-02)
- [x] Physical-device fixes (2026-06-05): removed invalid live HLS fallback; cache-busted thumbnails;
  thumbnail timestamp badge; unified camera browser; preload + reorder
- [x] Camera Detail Timeline previews (2026-06-07, demo-smoke only — re-verify under auth in Phase 0)
- [x] iPad 4-column grid (2026-06-10); AVAudioSession launch config (2026-06-10, but setActive still
  missing — fixed in Phase 1)

## Constraints
- iOS 18+ minimum (the codebase targets 18; Swift 5.10 language mode + strict-concurrency `complete`,
  NOT Swift 6 — correct the README claim or flip to 6.0 in v1).
- Single SwiftUI codebase for iPhone + iPad.
- No cloud component; all infra runs on the user's network. **No hosted relay / backend** (see
  decisions.md 2026-05-22) — self-hosted, fork-to-use.
- No third-party analytics or crash reporting.
