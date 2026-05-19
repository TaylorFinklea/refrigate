# Refrigate — Native iOS Client for Frigate NVR

**Status:** Approved direction (Full Native), spec under review
**Date:** 2026-05-18
**Owner:** taylor.finklea@gmail.com

## Vision

A first-class native iOS/iPadOS app for [Frigate NVR](https://frigate.video) that delivers the full Frigate web feature set with great push notifications, sub-second live latency, and Scrypted-grade UI polish. Connects to a user-owned, self-hosted Frigate backend.

## Goals

- **Feature parity with the Frigate web UI**, reached incrementally across phases.
- **First-class push notifications** with rich payloads (snapshot image, camera, label, zone) and actionable categories — solving the PWA's primary failure mode.
- **Extremely fast cold start** — opening the app feels instant on a warm network, < 2s to first live frame on Wi-Fi.
- **Scrypted-level UI polish** — clean typography, deliberate motion, dense-but-readable layouts, dark-first.
- **iPad-class layouts** from the same codebase via SwiftUI adaptive containers.

## Non-Goals

Out of scope for the entire v0.x line (iPhone + iPad only):

- macOS, watchOS, tvOS, visionOS. Catalyst macOS and a watchOS companion are noted under "Beyond v0.5" as possible directions, not commitments.
- Hosting Frigate itself, managing the Frigate backend, or replacing its config tooling.
- Multi-user / shared-account features beyond what Frigate's auth already provides.
- Real-time collaboration, social features, or anything beyond an NVR client.
- Cloud sync of app state — settings live on-device and in Keychain.

## Approach Decision

**Full native, no WKWebView fallback.** Confirmed during brainstorming (2026-05-18).

Implication: every Frigate config screen we want to support must be implemented natively. This raises the long-tail surface area but produces a coherent UX and avoids hybrid seams. We mitigate scope risk by **strict phasing** (below) — early phases land daily-use features; advanced config is deferred to later phases without blocking shipment.

## Architecture

```
┌─────────────────────────────────────────────────────────────┐
│                     iOS Device                              │
│  ┌────────────────────────────────────────────────────┐    │
│  │  Refrigate App (SwiftUI + Swift Concurrency)       │    │
│  │  ┌──────────┐  ┌──────────┐  ┌─────────────────┐   │    │
│  │  │ Features │  │  Design  │  │   Foundation    │   │    │
│  │  │  Live    │  │  System  │  │  FrigateClient  │   │    │
│  │  │  Events  │  │ (tokens, │  │  StreamPlayer   │   │    │
│  │  │ Records  │  │  comps)  │  │  MQTTClient     │   │    │
│  │  │ Settings │  │          │  │  Keychain       │   │    │
│  │  └──────────┘  └──────────┘  └─────────────────┘   │    │
│  └────────────────────┬───────────────────────────────┘    │
│                       │                                     │
│                       │ HTTPS / WSS / WebRTC                │
└───────────────────────┼─────────────────────────────────────┘
                        │
        ┌───────────────┼─────────────────┐
        ▼                                 ▼
┌────────────────┐               ┌──────────────────┐
│  Frigate       │               │ Refrigate-       │
│  Server        │◄──MQTT───────│ Notifier (Go)    │
│  (REST/WS/RTC) │               │ subscribes to    │
│                │               │ frigate/events,  │
└────────────────┘               │ sends APNs       │
                                 └────────┬─────────┘
                                          │ APNs
                                          ▼
                                  Apple Push Service
                                          │
                                          ▼
                                  ┌────────────────┐
                                  │  iOS Device    │
                                  │  (Refrigate)   │
                                  └────────────────┘
```

### Components

**`ios/Refrigate/` — SwiftUI app**

- `App/` — App entry, scene config, root navigation, deep-link router.
- `Features/Live/` — Single-cam fullscreen, grid view, audio toggle, PTZ controls (where supported).
- `Features/Events/` — Reverse-chronological feed, thumbnail grid, filters, event detail.
- `Features/Recordings/` — Continuous timeline scrubber, per-camera playback.
- `Features/Notifications/` — APNs handler, deep-link target for tapped notifications, in-app notification center.
- `Features/Settings/` — Server connection, account, notification prefs, app preferences.
- `Frigate/` — Typed API client over Frigate's REST endpoints, JSON Codable models, MQTT subscriber, auth flow.
- `Streaming/` — `StreamPlayer` protocol with `HLSPlayer` (AVKit) and `WebRTCPlayer` (go2rtc) implementations; automatic fallback.
- `DesignSystem/` — Color/spacing/type tokens, reusable components (Card, Chip, MetricRow, ThumbnailGrid), Liquid Glass-ready surfaces.
- `Storage/` — CoreData persistent store for cached events, thumbnails, server profiles.

**`notifier/` — Go relay service**

- Subscribes to Frigate MQTT topic `frigate/events`.
- Fetches snapshot from `/api/events/<id>/snapshot.jpg`.
- Sends APNs notification with rich payload (image, camera, label, zone, event id for deep-link).
- Stores APNs device tokens in SQLite (registered by the app via `POST /devices`).
- Configurable per-device filters (mute camera, mute label, do-not-disturb hours) — synced from the app.
- Single-binary Go service, ~500 LoC, distributed as a Docker image alongside Frigate.

## Phasing

Each phase is an independently shippable build. Each gets its own spec → plan → implementation cycle per the substantial-work convention.

### Phase 1 — v0.1 "Daily Driver" *(this spec's implementation target)*

Make the app usable as the *primary* way the user interacts with Frigate, even before notifications land.

- Server connection flow (URL + auth — Frigate JWT and/or reverse-proxy basic).
- Single-server support (multi-server deferred to Phase 4).
- **Cameras list** with live thumbnails (snapshot polling every 2s when grid is visible).
- **Single-camera live view** — full-screen, HLS by default, WebRTC opt-in per camera.
- **Multi-camera grid** — 2×2 / 3×3 layouts, adaptive on iPad.
- **Events feed** — reverse-chrono, thumbnail-rich, infinite scroll, per-event detail page with clip preview.
- **Basic filters** — by camera, by label (person/car/etc), by date range.
- **Settings** — server, account, app prefs, signout, dark/light/auto.
- **Connection-warm UX** — cached server state, optimistic grid render, skeleton states (no spinners-only).

**Out of scope for Phase 1:** push notifications, recordings timeline, two-way audio, zone/mask editing, multi-server.

**Phase 1 done = ** TestFlight build the user can run as their daily Frigate client for everything except notifications and timeline-based review.

### Phase 2 — v0.2 "Notifications"

- `notifier/` relay service (Go) — full implementation.
- APNs configuration in app (device token registration, mute/DND settings).
- Rich notification payload (snapshot, label, zone, camera).
- Notification action categories (View Live, Mark Reviewed, Mute Camera 1h).
- Deep-link from notification → event detail.
- Critical-alert support (opt-in, requires Apple entitlement).

### Phase 3 — v0.3 "Review"

- Continuous recording playback per camera.
- Timeline scrubber UI (gesture-driven, smooth on iPad).
- Object-detection overlay during scrub.
- Event filter expansion (zone, sub-label, score threshold).
- Snapshot/clip export and share-sheet.

### Phase 4 — v0.4 "Control"

- Two-way audio (where camera + Frigate support).
- PTZ controls (cameras that support ONVIF PTZ via Frigate).
- Per-camera notification config.
- Multi-server support.
- Camera enable/disable.

### Phase 5 — v0.5 "Config"

- Motion mask editor (gesture-based polygon drawing on snapshot).
- Zone editor.
- Raw config YAML editor with linting.
- System dashboard (CPU/GPU/storage/recordings retention).
- Birdseye view.

### Beyond v0.5

- Catalyst macOS.
- watchOS companion (quick glance at recent events, mute toggle).
- Home Screen widgets (latest event thumbnail).
- Live Activities for active detections.

## Stack

- **Language:** Swift 5.10+
- **UI:** SwiftUI (iOS 17+ minimum to leverage Observation, NavigationStack, ContentUnavailableView)
- **Concurrency:** Swift Concurrency end-to-end (async/await, actors, structured tasks). Strict concurrency checking on from day one.
- **Networking:** `URLSession` with HTTP/2; `swift-nio` indirectly via MQTT client.
- **MQTT:** `MQTTNIO` (SwiftNIO-based) for live event subscription when foreground.
- **Streaming:** `AVKit` for HLS; `WebRTC` (Google build) for go2rtc paths.
- **Persistence:** CoreData (events/thumbnails cache, server profiles), Keychain (credentials, JWTs).
- **Crypto:** CryptoKit for cert pinning option.
- **Testing:** Swift Testing (not XCTest); UI tests via XCUITest where needed.
- **Build:** Xcode 16+, SwiftPM for dependencies. No CocoaPods.

**Notifier service:**

- **Language:** Go 1.22+
- **MQTT:** `paho.mqtt.golang`
- **APNs:** `sideshow/apns2`
- **Persistence:** SQLite via `mattn/go-sqlite3`
- **HTTP:** stdlib `net/http` + `chi` router
- **Packaging:** Multi-arch Docker image (`linux/amd64`, `linux/arm64`)

## Repo Layout

```
refrigate/
├── ios/
│   ├── Refrigate.xcodeproj
│   ├── Refrigate/
│   │   ├── App/
│   │   ├── Features/{Live,Events,Recordings,Notifications,Settings}/
│   │   ├── Frigate/
│   │   ├── Streaming/
│   │   ├── DesignSystem/
│   │   └── Storage/
│   ├── RefrigateTests/
│   └── RefrigateUITests/
├── notifier/
│   ├── cmd/refrigate-notifier/
│   ├── internal/{mqtt,apns,store,http}/
│   ├── Dockerfile
│   └── go.mod
├── docs/
│   └── superpowers/specs/        # design docs (this file lives here)
└── .docs/ai/                     # handoff state (per AGENTS.md)
```

## Frigate API Surface (Phase 1)

Endpoints consumed:

- `GET /api/config` — server config, camera list, capabilities.
- `GET /api/<camera>/latest.jpg` — live thumbnails (polled).
- `GET /api/events?limit=N&before=ts&cameras=...&labels=...` — event feed.
- `GET /api/events/<id>` — event detail.
- `GET /api/events/<id>/snapshot.jpg` — event snapshot.
- `GET /api/events/<id>/clip.mp4` — event clip.
- `GET /live/<camera>/index.m3u8` — HLS stream.
- `GET /live/webrtc` (go2rtc) — WebRTC offer/answer for low-latency.
- `POST /api/login` — JWT auth (when Frigate auth enabled).

Authentication strategy: detect Frigate's auth mode at connection time. Support JWT (modern), basic-auth (reverse-proxy), and no-auth (LAN-only). Store credentials in Keychain keyed by server URL.

## Performance / "Extremely Fast" Tactics

1. **Cold-start prefetch.** On `applicationDidFinishLaunching`, kick off DNS resolution + TLS handshake to the cached server URL before any view appears. Render cached camera grid from CoreData immediately; swap in live data when it arrives.
2. **HTTP/2 multiplexing.** All thumbnails fetched over a single warm connection.
3. **WebRTC for live.** Sub-second first-frame via go2rtc handshake; HLS fallback only if WebRTC handshake fails.
4. **Background refresh.** A modest `BGAppRefreshTask` keeps event cache + recent thumbnails warm so foregrounding feels instant.
5. **Optimistic UI everywhere.** No bare loading spinners; always show cached state with a freshness indicator.
6. **Pre-decoded thumbnails.** Decode JPEGs off-main-actor; cache decoded `UIImage` in memory by event id with LRU eviction.

## UI/UX Principles

- **Dark-first**, but proper light mode (not a recolor).
- **Density without clutter.** iPad layouts use multi-column NavigationSplitView; iPhone stays single-column.
- **Motion conveys state**, never decorates.
- **Liquid Glass** surfaces where iOS 26+ supports it; graceful fallback to materials on iOS 17–25.
- **One-thumb operation** for live view and event triage — primary actions reachable from the bottom 40% of the screen.
- **Haptics** for state-change confirmation (camera mute, mark-reviewed) — never for arrival of new content.

A separate UX spec (mockups, component library) is produced before Phase 1 implementation begins, using the `frontend-design` and `figma-create-design-system-rules` skills.

## Security

- All credentials in Keychain. Never `UserDefaults`.
- Optional cert pinning per server (pinned to the leaf cert hash, with override flow).
- APNs device tokens are not credentials — registered with the notifier service over HTTPS.
- The notifier service runs in the user's network alongside Frigate; no cloud component, no third-party push relay.
- The app does **not** phone home — no analytics, no crash reporting to third parties in v1. (Local-only crash logs available in Settings.)

## Open Risks

| Risk | Mitigation |
|---|---|
| WebRTC integration with go2rtc has rough edges in Frigate releases | HLS fallback is the safe default; WebRTC is opt-in per camera in v0.1. |
| Frigate API evolves between releases | Version-detect on connect; gate features by server version. Document tested versions in README. |
| Notifier service complicates user setup | Ship a `docker-compose.yml` that drops alongside the standard Frigate compose. Document a 60-second install. |
| APNs entitlement (Critical Alerts) requires Apple approval | Ship v0.2 with normal notifications first; pursue Critical Alerts as a separate entitlement request after v0.2. |
| Full-native config screens (Phase 5) are a lot of surface area | Phase 5 is non-blocking; Frigate's web UI remains accessible from the user's browser for power-user config until then. |

## Testing Strategy

- **Unit tests** with Swift Testing for all of `Frigate/` (API client), `Streaming/` (player state machines), and any non-trivial view-model logic.
- **Snapshot tests** for `DesignSystem/` components.
- **Integration tests** against a real Frigate instance (running in CI via Docker compose) for the API client.
- **UI tests** sparingly, focused on critical flows: connect → see cameras → tap into live, and notification → deep-link.
- **Manual test matrix** for streaming (HLS, WebRTC, low-bandwidth, cellular handoff).

## What "Done" Means for This Spec

Implementation of Phase 1 only. Subsequent phases are sketched here to make sure Phase 1 doesn't paint us into corners — but they will get their own specs.

**Phase 1 acceptance criteria:**

- TestFlight build installs and runs on iOS 17+ iPhone and iPad.
- User can connect to their Frigate server in under 30 seconds from app launch.
- Cameras list shows live-ish (≤2s stale) thumbnails for all cameras.
- Tapping a camera shows live video in < 2s on Wi-Fi.
- Events feed loads recent events with thumbnails in < 1s on warm cache.
- App relaunches with cached state visible before network completes.
- All Phase 1 code is covered by Swift Testing unit tests for non-UI logic.
- README documents server requirements and connection setup.

---

*Subsequent phases will be specified individually as we approach them. This document covers the v1 vision and Phase 1 implementation scope.*
