# Roadmap

> Durable goals and milestones. Updated when scope changes, not every session.

## Vision

A first-class native iOS/iPadOS client for self-hosted Frigate NVR with rich push notifications and Scrypted-grade UI polish.

## Now / Next / Later

### Now
- [x] User reviews the v1 design spec at `docs/superpowers/specs/2026-05-18-refrigate-design.md`
- [x] Produce Phase 1A implementation plan
- [x] Implement Plan 1A — server connection + cameras list
- [x] Smoke-test Plan 1A against a real Frigate server (verified 2026-05-18: 11+ cameras load)
- [ ] Merge `phase-1a` to `main`
- [ ] Brainstorm and spec Phase 1B (design system + live thumbnails + HLS/WebRTC)

### Next
- [ ] Spec & plan Phase 1B — design system, thumbnails, HLS/WebRTC live view, multi-camera grid
- [ ] Spec & plan Phase 1C — events feed, filters, CoreData cache, cold-start prefetch

### Later
- [ ] Phase 2 spec — notifier service + APNs
- [ ] Phase 3 spec — recordings timeline + scrubber
- [ ] Phase 4 spec — two-way audio + PTZ + multi-server
- [ ] Phase 5 spec — native config screens (motion masks, zones)

## Milestones

### M1: v0.1 "Daily Driver" — TestFlight
Phase 1A done; 1B and 1C remain. Once all three ship the milestone is met.

### M2: v0.2 "Notifications"
Notifier relay service shipping with rich APNs notifications and deep-links.

### M3: v0.3 "Review"
Continuous recording playback with timeline scrubber.

## Backlog

> Empty. Next planning unit is the Plan 1B spec.

## Constraints

- iOS 17+ minimum (SwiftUI Observation, NavigationStack).
- Single SwiftUI codebase for iPhone + iPad.
- No cloud component; all infra runs on the user's network.
- Strict Swift concurrency from day one.
- No third-party analytics or crash reporting.
