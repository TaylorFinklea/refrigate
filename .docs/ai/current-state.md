# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`phase-1a` (not yet merged to `main`)

## Last Session Summary

**Date**: 2026-05-18

- Implemented Plan 1A end-to-end on `phase-1a` branch.
- Frigate API client (`FrigateClient`, `FrigateHTTPClient`, `FrigateAuth`) with full Swift Testing coverage — 19 tests, all passing.
- Keychain credential persistence (`KeychainStore`) supporting bearer and basic credentials.
- `ServerProfileStore` for active-server state in `UserDefaults`.
- SwiftUI screens: `ConnectionScreen`, `CamerasListScreen`, `SettingsScreen`.
- `RootView` routes between the connect flow and a Cameras/Settings tab bar.
- Dedicated `Refrigate-Test` simulator (iPhone 16, iOS 26.0) used to avoid touching other projects' sims.

## Build Status

- iOS: builds clean on Xcode 26, iOS 26.0 simulator.
- Tests: 21/21 passing via `make test`.
- Smoke-tested 2026-05-18 against the user's real Frigate server: sign-in succeeds, full camera list (~11+ cameras across `basement01`, `deck01`, `frontdoor01`, etc.) loads with tracked-object metadata. Sign Out and re-sign-in work.

## Blockers

- None for Plan 1A. Next: Plan 1B (design system + thumbnails + HLS/WebRTC live view).

## Open Questions

- Should `phase-1a` be merged to `main` directly or should we accumulate Plans 1A + 1B + 1C on the same long-running branch and merge as v0.1? Leaning toward per-plan merge.

## Deviations from the Plan

- Makefile destination uses `Refrigate-Test` simulator instead of `iPhone 15` (xcodegen 17.x doesn't ship pre-baked iPhone 15 simulators in Xcode 26). README now documents how to create the simulator.
- `MockHTTPSession` uses `OSAllocatedUnfairLock` instead of `NSLock` because Swift 6 strict concurrency forbids `NSLock.lock()` in async contexts.
- `KeychainStore` is `@unchecked Sendable` with `@preconcurrency import KeychainAccess` because the upstream library predates Swift 6 Sendable annotations even though its `Keychain` wrapper is internally thread-safe.
- `ConnectionViewModel.submitCredentials` verifies basic-auth credentials against `/api/config` before persisting them (the original plan did not — discovered during the spec self-review pass).
