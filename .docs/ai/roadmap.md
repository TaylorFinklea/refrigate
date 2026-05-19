# Roadmap

> Durable goals and milestones. Updated when scope changes, not every session.

## Vision

A first-class native iOS/iPadOS client for self-hosted Frigate NVR with rich push notifications and Scrypted-grade UI polish.

## Now / Next / Later

### Now
- [ ] User reviews the v1 design spec at `docs/superpowers/specs/2026-05-18-refrigate-design.md`
- [ ] Produce Phase 1 implementation plan via `superpowers:writing-plans` (blocked on spec approval)

### Next
- [ ] Scaffold Xcode project under `ios/` with SwiftPM dependencies
- [ ] Build Frigate API client (`Frigate/`) with auth-mode detection
- [ ] Build the design system foundation (`DesignSystem/`)

### Later
- [ ] Phase 2 spec — notifier service + APNs
- [ ] Phase 3 spec — recordings timeline + scrubber
- [ ] Phase 4 spec — two-way audio + PTZ + multi-server
- [ ] Phase 5 spec — native config screens (motion masks, zones)

## Milestones

### M1: v0.1 "Daily Driver" — TestFlight
Phase 1 of the design doc. Connect to a Frigate server, view cameras live, browse recent events. Notifications and timeline-scrubbing reviews come later.

### M2: v0.2 "Notifications"
Notifier relay service shipping with rich APNs notifications and deep-links.

### M3: v0.3 "Review"
Continuous recording playback with timeline scrubber.

## Backlog

> No backlog items yet — first work is producing the implementation plan from the approved spec.

## Constraints

- iOS 17+ minimum (SwiftUI Observation, NavigationStack).
- Single SwiftUI codebase for iPhone + iPad.
- No cloud component; all infra runs on the user's network.
- Strict Swift concurrency from day one.
- No third-party analytics or crash reporting.
