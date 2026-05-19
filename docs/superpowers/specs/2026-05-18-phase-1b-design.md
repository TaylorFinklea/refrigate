# Phase 1B — Live View, Multi-Camera Grid, Design System

**Status:** Spec under review
**Date:** 2026-05-18
**Owner:** taylor.finklea@gmail.com
**Builds on:** [Phase 1A](2026-05-18-refrigate-design.md) (Foundation: connection + cameras list)

## Vision

Make Refrigate the *actually-usable* Frigate client: open the app and see your cameras live, with sub-second latency on demand. Plan 1A proved the foundation; Plan 1B is when the app starts to feel like Scrypted.

## Goals

- **Live thumbnails on the cameras list and grid.** No more text-only rows.
- **Multi-camera grid** that holds up to 12+ cameras gracefully across iPhone and iPad sizes.
- **Camera Detail screen** with HLS playback by default and **WebRTC** (via Frigate's bundled go2rtc) as the low-latency path.
- **A real design system** — semantic color/type/spacing tokens and ~5 reusable components — so subsequent phases compose cleanly instead of one-offing.
- **Silent re-login** when the `frigate_token` cookie expires, removing Plan 1A's "sign out → sign in" workaround.
- **Pretty camera names** — `frontdoor01` → "Frontdoor 01", `front_door` → "Front Door" — without losing the raw Frigate ID.

## Non-Goals

- **Per-camera display-name override** (raw Frigate name + auto-pretty stays the only source of truth in 1B; override comes in Plan 4 alongside the config screens).
- **Events feed, filters, CoreData persistence** (Plan 1C).
- **Two-way audio, PTZ, snapshot/clip export** (Plan 4).
- **Continuous recording playback / timeline scrubbing** (Plan 3).
- **Motion mask / zone editing** (Plan 5).
- **Multi-server** (Plan 4).
- **Birdseye composite** (Plan 5).

## Approach

### Three-tab navigation

After Plan 1B the connected app has three tabs (Events in Plan 1C will make it four):

| Tab | Source | Refresh |
|---|---|---|
| Cameras | Vertical list, small thumbnail per row | poll `/api/<camera>/latest.jpg` every 10s while visible |
| Grid | Adaptive grid (2/3/4 cols), larger tiles | poll every 5s while visible |
| Settings | Server identity, sign-out | static |

Tapping a camera in either tab pushes the **Camera Detail** screen.

### Camera Detail screen

```
┌─────────────────────────────┐
│  ← Cameras    Front Door 01 │
├─────────────────────────────┤
│                             │
│      [ live video ]         │  ← HLS by default,
│                             │     WebRTC opt-in toggle
│  ⏸  🔊  ⛶                   │     (mute / fullscreen)
├─────────────────────────────┤
│ Status                      │
│   Enabled            ✅      │
│   Audio              ✅      │
│   Tracked Objects           │
│   ┌───┐ ┌─────┐ ┌─────┐    │
│   │car│ │person│ │dog│      │  ← RefChip components
│   └───┘ └─────┘ └─────┘    │
└─────────────────────────────┘
```

The video container fills the safe-area on top; metadata is a scrollable section below. On iPad, the layout becomes side-by-side (video left, metadata right).

### Streaming architecture

```
StreamPlayer (protocol)
├─ HLSPlayer        wraps AVPlayer / AVPlayerLayer
└─ WebRTCPlayer     wraps RTCPeerConnection + RTCMTLVideoView

StreamCoordinator
  ├─ chooses initial player based on user toggle (default: WebRTC)
  ├─ falls back HLS if WebRTC handshake fails within 4 seconds
  └─ publishes a State stream (.connecting/.playing/.failed)

VideoSurface (UIViewRepresentable)
  ├─ swaps the underlying UIView when player switches
  └─ exposed to SwiftUI as a regular View
```

`StreamPlayer` is a tiny protocol — `start()`, `stop()`, `setMuted(_:)`, plus a `state: AsyncStream<State>`. Both players conform; the coordinator picks one and bridges to SwiftUI through `VideoSurface`. SwiftUI never touches AVKit or WebRTC directly.

### WebRTC integration

- **Dependency:** `stasel/WebRTC` (SwiftPM-friendly prebuilt XCFramework — releases pin to specific Chromium WebRTC milestones; we'll target the latest M-numbered release at implementation time).
- **Handshake:** Frigate exposes go2rtc's WebRTC offer/answer endpoint at `POST /live/webrtc/api/webrtc?src=<camera>`. (Verified path for Frigate 0.14+; spec implementation Task adds a build-time constant we can swing if your install differs.)
  1. Build `RTCPeerConnection` with `recvOnly` audio + video transceivers; ICE servers default to `stun:stun.l.google.com:19302` (overridable in Settings later).
  2. `createOffer()` → set local description.
  3. `POST` the offer SDP to the Frigate endpoint, parse the answer SDP, set remote description.
  4. Wait for ICE to settle, render first frame to `RTCMTLVideoView`.
- **Permissions:** receive-only WebRTC does not require camera/microphone permissions on iOS. Confirmed against current iOS 17/18 behavior.
- **Audio:** muted by default; the in-screen mute button toggles `AVAudioSession` activation and routes audio through the speaker (no Bluetooth bias).

### HLS fallback

- **Dependency:** none (AVKit is built in).
- **URL:** `/api/<camera>/master.m3u8` (current Frigate path; configurable build-time constant alongside the WebRTC one).
- Player is `AVPlayer` + `AVPlayerLayer` inside a `UIView`. HLS handles its own buffering, codec selection, and audio routing.
- **Latency:** 2–10 seconds — explicitly acknowledged in the UI's "HLS" indicator chip.

### Thumbnail strategy

- `ThumbnailService` actor owns per-camera state: latest decoded `UIImage`, last-refresh timestamp, in-flight task.
- A SwiftUI `RefThumbnail` view reads from `ThumbnailService` and asks it to start refreshing on `.onAppear` / stop on `.onDisappear`.
- Refresh cadence is supplied by the call site (10s for list rows, 5s for grid tiles).
- Decode happens off-MainActor; only the final `UIImage` is published.
- In-memory cache only in Plan 1B; CoreData persistence lands in Plan 1C.

### Auto-relogin

- Inside `FrigateClient`, wrap any request through a `withRelogin` helper that:
  1. Executes the request.
  2. On `FrigateError.unauthorized`, looks up the stored `KeychainStore.StoredCredential.frigateLogin(user, pass)` for this server.
  3. Calls `/api/login` again.
  4. Retries the original request once.
  5. If retry still fails with unauthorized, surfaces the error so the UI can route back to the Connection screen.
- The retry is invisible to call sites — the cameras screen never sees the 401 in the happy case.
- Doesn't apply to `.basic` credentials (those are sent on every request) or `.bearer` (treated as a static token; no re-issue path).

### Design system

A `DesignSystem/` folder with two layers:

**Tokens (semantic, not raw values)**

- `Color.refSurface`, `Color.refSurfaceElevated`, `Color.refForeground`, `Color.refForegroundMuted`, `Color.refAccent`, `Color.refDanger`, `Color.refSuccess` — defined for both light and dark, used everywhere.
- `Spacing.refXS/S/M/L/XL` (4/8/12/16/24 pt by default).
- `Typography.refTitle`, `refHeadline`, `refBody`, `refCaption`, `refMono` — return `Font` values built off Dynamic Type.

**Primitives**

- `RefCard` — rounded surface with elevation; the workhorse container.
- `RefChip` — small rounded label (used for tracked objects, status indicators).
- `RefThumbnail` — async-loading thumbnail with placeholder, error state, and refresh cadence.
- `RefStateView` — unified loading / empty / error view (replaces ad-hoc `ContentUnavailableView` calls).
- `RefMetricRow` — label + value pair used in Settings and Camera Detail.

Plan 1B doesn't ship Liquid Glass styling (iOS 26 features stabilize through 2026); the design system leaves room to swap surface materials in a later pass without touching call sites.

### Camera name prettification

Pure function `Camera.displayName` derived from `name`:

```
1. Replace `_` and `-` with spaces.
2. Split off any trailing digit run.
3. Title-case the non-digit portion.
4. Re-attach the digit run with a single space.

  "frontdoor01"   -> "Frontdoor 01"
  "front_door"    -> "Front Door"
  "front-door-03" -> "Front Door 03"
  "cam1"          -> "Cam 1"
  "Driveway"      -> "Driveway"           (already title-cased, untouched)
```

`Camera.name` stays the raw identifier and is what we send back to Frigate. `displayName` is what the UI shows. A small set of test cases captures the corner cases.

## Architecture (file layout additions)

```
ios/Refrigate/
├── DesignSystem/                                 # NEW
│   ├── Tokens/
│   │   ├── Color+Ref.swift
│   │   ├── Spacing+Ref.swift
│   │   └── Typography+Ref.swift
│   └── Components/
│       ├── RefCard.swift
│       ├── RefChip.swift
│       ├── RefThumbnail.swift
│       ├── RefStateView.swift
│       └── RefMetricRow.swift
├── Frigate/
│   ├── Models/
│   │   └── Camera.swift                          # +displayName helper
│   ├── FrigateClient.swift                       # +snapshotURL, +hlsURL, +webrtcURL
│   └── ReloginInterceptor.swift                  # NEW (auto-relogin)
├── Features/
│   ├── Cameras/
│   │   ├── CamerasListScreen.swift               # MODIFIED: thumbnails
│   │   └── CamerasListRow.swift                  # NEW
│   ├── Grid/                                     # NEW
│   │   ├── GridScreen.swift
│   │   └── GridTile.swift
│   └── CameraDetail/                             # NEW
│       ├── CameraDetailScreen.swift
│       ├── CameraDetailViewModel.swift
│       └── MetadataSection.swift
├── Streaming/                                    # NEW
│   ├── StreamPlayer.swift                        # protocol + State enum
│   ├── HLSPlayer.swift
│   ├── WebRTCPlayer.swift
│   ├── StreamCoordinator.swift
│   └── VideoSurface.swift                        # UIViewRepresentable
├── Thumbnails/                                   # NEW
│   ├── ThumbnailService.swift                    # actor
│   └── ThumbnailKey.swift
└── App/
    └── RootView.swift                            # MODIFIED: third tab (Grid)
```

## Phasing within Plan 1B

The implementation plan will sequence these sub-phases so the app stays runnable after each commit:

1. **Design system** (tokens + primitives). No behavior change but unlocks every screen below.
2. **Camera name prettification** + helper tests.
3. **`ThumbnailService` + `RefThumbnail`**. Cameras list rows gain a thumbnail.
4. **Grid tab**. Reuses `RefThumbnail`; just a different layout.
5. **HLS player + Camera Detail screen** (no WebRTC yet). Tap any camera → live video.
6. **WebRTC player + StreamCoordinator + fallback**. Default to WebRTC, fall back to HLS.
7. **Auto-relogin interceptor**. Silent recovery from cookie expiry.

Each numbered chunk is one to three plan tasks; the user can stop at any commit boundary and the app still works.

## Performance Targets

- **Cold start to camera list visible:** < 1.5 s on Wi-Fi (cached server profile + warm DNS).
- **Tap-to-first-frame, WebRTC path:** < 1 s on Wi-Fi.
- **Tap-to-first-frame, HLS path:** < 3 s on Wi-Fi.
- **Grid tile thumbnail refresh:** completes within 1 s of poll fire.
- **Idle memory with grid visible (11 cameras):** < 150 MB resident.

These are aspirational and measured during manual smoke; not gated by automated tests in Plan 1B.

## Testing Strategy

- **Unit tests (Swift Testing):**
  - `Camera.displayName` corner cases (numbers, underscores, hyphens, mixed case, all-caps).
  - `ThumbnailService` cache hit/miss, in-flight de-duplication, cancellation on disappear.
  - `StreamCoordinator` fallback logic (WebRTC fails → HLS picks up).
  - `ReloginInterceptor` 401 → re-login → retry; second 401 → propagate.
- **Snapshot tests** for `RefCard`, `RefChip`, `RefThumbnail`, `RefStateView`, `RefMetricRow` (light/dark, size class variations).
- **Integration tests** (manual): smoke against real Frigate. Both HLS and WebRTC paths, plus cookie-expiry forced via `xcrun simctl uninstall` round-trips.

## Risks

| Risk | Mitigation |
|---|---|
| `stasel/WebRTC` framework binary is large (~80–120 MB) and inflates app size | Acceptable for v0.x; revisit before public TestFlight launch. App size budget isn't pinned yet. |
| go2rtc WebRTC endpoint path varies across Frigate releases | Build-time constant + a quick "auto-detect" probe (try `/live/webrtc/api/webrtc`, fall back to `/api/go2rtc/api/webrtc`). Surface failure cleanly. |
| `stasel/WebRTC` lags Chromium WebRTC releases | Pin to a known-good release; upgrade deliberately. Track in `decisions.md`. |
| WebRTC tile/sub-second latency tempts us to use it for grid thumbnails | Explicitly disallowed: grid stays HTTP-snapshot only. WebRTC is per-camera live view only. |
| iPad layouts get tested late and surface surprises | First task that adds new screens lays out adaptive `NavigationSplitView` for iPad from day one; iPad simulator runs in the manual smoke step. |
| Polling 11+ thumbnails on cellular drains data | Acceptable in 1B; bandwidth-aware throttling becomes a Plan 1C task. |

## Acceptance Criteria

Plan 1B is done when:

- All three tabs (Cameras / Grid / Settings) render on iPhone and iPad.
- Cameras list shows a live-ish thumbnail per row, refreshing every 10 s while the screen is visible.
- Grid tab shows all configured cameras in a responsive 2/3/4-column grid, refreshing every 5 s.
- Tapping any camera in either tab opens the Camera Detail screen with live video.
- WebRTC is the default playback path; HLS takes over automatically when WebRTC fails to handshake within 4 s.
- The user can mute/unmute the live audio and enter fullscreen.
- Closing the app, waiting for the cookie to expire, and reopening lands directly on the cameras list (no re-prompt for credentials) — provided the stored credential is `.frigateLogin`.
- Pretty camera names show consistently across list, grid, and detail screen.
- All unit + snapshot tests pass under `make test`.
- Manual smoke against the real Frigate server: every camera streams in both modes; auto-relogin works.

---

*Plan 1C (Events feed) gets specified after Plan 1B is implemented and merged.*
