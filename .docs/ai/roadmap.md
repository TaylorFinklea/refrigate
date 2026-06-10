# Roadmap

> Durable goals and milestones. Updated when scope changes, not every session.

## Vision

A first-class native iOS/iPadOS client for self-hosted Frigate NVR with rich push notifications and Scrypted-grade UI polish.

## Now / Next / Later

### Now
- [x] Phases 1A + 1B + 1C implemented, smoke-tested, merged to `main` and tagged `v0.1` (2026-05-20)
- [x] M1 "Daily Driver" milestone reached
- [x] Brainstorm + spec Phase 2 — notifier service + APNs push notifications
- [x] Implement Plan 2A — Go notifier service (branch `phase-2a`)
- [x] Write + implement Plan 2B — iOS push integration (push entitlement, registration, Notification Service Extension, deep-link)
- [x] Package the notifier as a Home Assistant add-on (`notifier/` + repo-root `repository.yaml`)
- [x] M2 hardening pass driven by 2026-05-30 bug-sweep (`.docs/ai/phases/m2-hardening-spec.md`) — aps-environment split, push state machine, NSE timeout, cold-start deep-link safety, EventSync + Frigate query encoding, WebRTC/stream lifecycle, notifier HTTP hardening, APNs SendResult + env-swap, Frigate client correctness, snapshot cache cap, SQLite WAL, HA add-on bootstrap, Alpine bump, test coverage
- [x] iPad first-launch privacy crash fix (2026-06-02) — `NSMicrophoneUsageDescription` (WebRTC `AVAudioSession.playAndRecord` init) + `NSLocalNetworkUsageDescription` (RFC1918 Frigate URLs); explicit `schemes.Refrigate` block so `make test` survives xcodegen version drift
- [x] DEVELOPMENT_TEAM kept in gitignored `ios/Local.xcconfig` (2026-06-02) — env-var indirection broke under non-interactive shells, so every regen clobbered the Team ID. `project.yml` now references the xcconfig; team ID survives every regen and stays out of git
- [x] Simulator drive + polish pass (2026-06-02) — bugs #3 (NavigationLink on iPhone), #1 (iPad form widths), #5 (snapshot fallback behind WebRTC view), #7 (ShareLink overlay), #8 (iPad Grid de-NavigationSplitView'd). Bug #6 (event score=0%) deferred for real-server verification — demo may legitimately have 0-score events
- [x] Physical-device live-view product-test fix (2026-06-05) — removed invalid `/api/<camera>/master.m3u8` HLS live fallback after device showed raw CoreMedia 404 overlay; Camera Detail is now WebRTC + latest-snapshot fallback only, with friendly failure copy
- [x] Physical-device thumbnail product-test fix (2026-06-05) — Cameras/Grid thumbnail polling now bypasses URL caches and appends `_refrigate_thumb=<n>` on forced refresh so `/api/<camera>/latest.jpg` does not freeze behind URLSession/proxy caching
- [x] Physical-device thumbnail timestamp affordance (2026-06-05) — Cameras/Grid thumbnails show a HomeKit-like clock badge for last successful update time, with tap-to-toggle exact timestamp
- [x] Unified camera browser (2026-06-05) — removed separate Grid tab; Cameras tab has persisted list / compact grid / large grid layout toggle
- [x] Camera browser preload + reorder (2026-06-05) — main Cameras tab no longer lazy-renders thumbnail rows/tiles, so every camera starts thumbnail polling with the screen; toolbar reorder sheet persists camera order across layouts
- [ ] Camera Detail Timeline real-server/device smoke — demo server smoke passed for metadata, MP4/GIF endpoints, framework media decode, and simulator camera-list launch; still need authenticated user-server/device Timeline UI playback because `frig.finklea.ninja` returns HTTP 401 without credentials and current harness cannot tap simulator UI
- [ ] Apple Developer portal setup for `dev.finklea.refrigate` (push capability, App Group, APNs `.p8` key)
- [ ] Install the Refrigate Notifier add-on in Home Assistant, then end-to-end verify M2 on a physical device

### Next
- [x] Phase 2 UX polish (2026-05-30): sidebarAdaptable TabView + per-tab NavigationSplitView for iPad; ConnectionScreen URL examples + Edit-Server-URL on credentials step; CamerasList/Grid friendly errors + Sign Out removed from toolbar; EventsList isInitialLoading + LoadMorePhase machine; EventDetailScreen ShareLink + clip-failure recovery; EventDetailLoader retry with case-specific copy; Settings friendly auth-mode labels
- [x] In-app credentials editor (defer-it from Phase 2): Settings -> Update Credentials sheet re-enters basic/jwt creds, verifies against Frigate before keychain save, and refreshes connected tabs after save
- [x] iOS 26 Liquid Glass adoption (2026-06-05) — availability-gated `RefGlass.swift` design-system wrappers for cards, chips, grouped controls, media overlays, and primary/secondary buttons; iOS 18 fallback preserves existing surfaces
- [ ] Physical-device WebRTC live verification — after HLS fallback removal, confirm same camera reaches live frames; if not, capture WebRTC logs/candidates/codecs and fix the true live transport issue
- [ ] Verify event clip playback on a physical device (works in code; iOS Simulator can't decode 2560×1920 H.264)
- [x] iPad landscape 4-column grid polish (2026-06-10) — compact camera grid is width-aware: 2 columns compact, 3 columns regular under 900pt, 4 columns on wide regular iPad landscape; large grid stays single-column
- [x] AVAudioSession setup at app launch (2026-06-10) — configure `.playAndRecord` / `.videoChat` with speaker + Bluetooth HFP routing defaults without activating the session during launch

### Later
- [ ] Phase 2.1 — notification actions, per-camera filtering, critical alerts
- [ ] Phase 3 spec — recordings timeline + scrubber
- [ ] Phase 4 spec — two-way audio + PTZ + multi-server + per-camera display name override
- [ ] Phase 5 spec — native config screens (motion masks, zones)

## Milestones

### M1: v0.1 "Daily Driver" — DONE (tagged v0.1, 2026-05-20)
Phases 1A + 1B + 1C — connect, live view, events feed. 49 tests passing.

### M2: v0.2 "Notifications" — in progress
Notifier relay service + rich APNs notifications + deep-links. Plans 2A (Go notifier) and 2B (iOS push) both code-complete on `phase-2a`. Remaining: Apple Developer portal setup, notifier deployment, and end-to-end verification on a physical device.

### M3: v0.3 "Review"
Continuous recording playback with timeline scrubber.

## Backlog

> Empty. Next planning unit is the Plan 1C spec.

## Constraints

- iOS 17+ minimum (SwiftUI Observation, NavigationStack).
- Single SwiftUI codebase for iPhone + iPad.
- No cloud component; all infra runs on the user's network.
- Strict Swift concurrency from day one.
- No third-party analytics or crash reporting.
