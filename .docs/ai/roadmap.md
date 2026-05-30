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
- [ ] Apple Developer portal setup for `dev.finklea.refrigate` (push capability, App Group, APNs `.p8` key)
- [ ] Install the Refrigate Notifier add-on in Home Assistant, then end-to-end verify M2 on a physical device

### Next
- [ ] Phase 2 UX polish (deferred from M2 hardening): NavigationSplitView + .sidebarAdaptable TabView for iPad; ConnectionScreen test-connection action + URL-format hints; CamerasList/Grid friendly error messages + Sign Out removed from toolbar; EventsList loading vs empty distinction + load-more end-of-feed; EventDetailScreen ShareLink + retry on clip failure; EventDetailLoader retry on deep-link error; Settings credentials editor + friendly auth-mode labels; iOS 26 Liquid Glass adoption
- [ ] HLS Cookie refresh on relogin (mid-stream auth-rotation) — wire ReloginInterceptor to notify HLSPlayer
- [ ] Verify event clip playback on a physical device (works in code; iOS Simulator can't decode 2560×1920 H.264)
- [ ] iPad landscape 4-column grid polish
- [ ] AVAudioSession setup at app launch (for live audio routing)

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
