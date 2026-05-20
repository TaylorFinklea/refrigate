# Roadmap

> Durable goals and milestones. Updated when scope changes, not every session.

## Vision

A first-class native iOS/iPadOS client for self-hosted Frigate NVR with rich push notifications and Scrypted-grade UI polish.

## Now / Next / Later

### Now
- [x] User reviews the v1 design spec at `docs/superpowers/specs/2026-05-18-refrigate-design.md`
- [x] Produce Phase 1A implementation plan
- [x] Implement Plan 1A — server connection + cameras list
- [x] Smoke-test Plan 1A against a real Frigate server (verified 2026-05-18)
- [x] Brainstorm and spec Phase 1B
- [x] Implement Plan 1B — design system + live view + Grid + auto-relogin
- [x] Smoke-test Plan 1B against a real Frigate server (verified 2026-05-19: WebRTC live working via go2rtc WebSocket signaling)
- [ ] Brainstorm and spec Phase 1C (events feed + filters + CoreData cache + cold-start prefetch)
- [ ] Decide on merge cadence (per-plan vs accumulate)

### Next
- [ ] iPad landscape 4-column grid polish
- [ ] AVAudioSession setup at app launch (for live audio routing)

### Later
- [ ] Phase 2 spec — notifier service + APNs
- [ ] Phase 3 spec — recordings timeline + scrubber
- [ ] Phase 4 spec — two-way audio + PTZ + multi-server + per-camera display name override
- [ ] Phase 5 spec — native config screens (motion masks, zones)

## Milestones

### M1: v0.1 "Daily Driver" — TestFlight
Phase 1A + 1B done; Plan 1C remains. Once 1C ships, the milestone is met.

### M2: v0.2 "Notifications"
Notifier relay service shipping with rich APNs notifications and deep-links.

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
