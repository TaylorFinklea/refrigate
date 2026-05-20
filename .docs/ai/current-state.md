# Current State

> Updated at the end of every work session. Read this first.

## Active Branch

`phase-1a` (Plans 1A + 1B accumulated; merge to `main` deferred until Plan 1C ships)

## Last Session Summary

**Date**: 2026-05-19

- Completed Plan 1B: design system tokens + primitives, camera name prettification, ThumbnailService + RefThumbnail polling, Grid tab with adaptive columns, Camera Detail with HLS + WebRTC + StreamCoordinator fallback, ReloginInterceptor wired through the connected app.
- Added `stasel/WebRTC` SwiftPM dependency (~85MB Chromium WebRTC M120 XCFramework).
- 38 tests passing under `make test` (up from 21 after Plan 1A).
- WebRTC + `@preconcurrency import` pattern: KeychainAccess and WebRTC both predate Swift 6 Sendable annotations.

## Build Status

- iOS: builds clean on Xcode 26, iOS 26.0 simulator under complete strict concurrency.
- Tests: 38/38 passing via `make test`.
- Smoke-tested 2026-05-19 against the user's real Frigate server: thumbnails, Camera Detail with WebRTC live video (over go2rtc WebSocket signaling) all working. HLS is dead code on Frigate 0.14+ but kept as a "we tried" fallback.

## Blockers

- None. Next: Plan 1C (events feed + filters + cache + cold-start prefetch).

## Open Questions

- Should we merge `phase-1a` to `main` now that 1B is solid, or wait for 1C? (Roadmap currently defers until all of 1B → 1C ship.)
- WebRTC `xcodebuild -resolvePackageDependencies` returns exit 74 ("file not found at .../WebRTC-M120.xcframework.zip") — but the regular `xcodebuild build` step downloads it successfully. Behavior reproducible; tracked as a known quirk, not a blocker.

## Plan 1B Deviations

- `resolvePackageDependencies` doesn't pre-fetch binary artifacts (only `build` does); `make build`/`make test` is the canonical way to populate the WebRTC artifact cache.
- WebRTC import uses `@preconcurrency` for the same reason as KeychainAccess.
- iPad 4-column grid layout from the spec is deferred to a polish pass (SwiftUI size classes don't distinguish iPad portrait from landscape cleanly).
- `ReloginInterceptorTests.reloginsAndRetriesOnUnauthorized` uses a stateful mock with `OSAllocatedUnfairLock` because MockHTTPSession doesn't share cookies with `URLSession.HTTPCookieStorage`.
- HLS for live video is dead on Frigate 0.14+; spec called for WebRTC-first + HLS-fallback but in practice WebRTC is the only working path. HLS player stays in the codebase since it costs nothing, but `client.hlsURL` returns a 404 path that we never expect to resolve.
- WebRTC signaling went through two iterations: WHEP-style POST to `/live/webrtc/api/webrtc?src=` returned nginx 405 because that path serves the web UI. The working path is go2rtc's WebSocket at `/live/webrtc/api/ws?src=` with JSON-encoded `webrtc/offer`, `webrtc/answer`, `webrtc/candidate` messages.
- AVPlayer doesn't share `HTTPCookieStorage.shared` with `URLSession`; cookies must be passed explicitly via `AVURLAssetHTTPHeaderFieldsKey`. Documented in `decisions.md`.
