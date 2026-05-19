# Refrigate

A native iOS / iPadOS client for [Frigate NVR](https://frigate.video) with first-class push notifications and a hand-tuned UI.

> Status: Phase 1A complete — server connection and camera list. Plans 1B (live view) and 1C (events) ship next.

## Why

Frigate's web UI is good, but its PWA notifications are weak on iOS. Refrigate replaces the mobile experience with a native app:

- Rich push notifications with snapshot previews and actions.
- Sub-second live latency via WebRTC (go2rtc).
- Native iPad layouts from the same codebase.
- No cloud, no analytics — connects directly to your self-hosted Frigate.

## Building

You'll need:

- Xcode 16 or later (iOS 17 SDK or newer)
- [xcodegen](https://github.com/yonaskolb/XcodeGen) — `brew install xcodegen`
- [xcbeautify](https://github.com/cpisciotta/xcbeautify) — `brew install xcbeautify`
- An iOS simulator named `Refrigate-Test` (or edit `Makefile` `DEST` to your preferred device)

```bash
git clone <your-fork>
cd refrigate
make generate    # generates ios/Refrigate.xcodeproj from project.yml
make test        # runs the test suite
make build       # builds the app target
open ios/Refrigate.xcodeproj
```

To create the default simulator:

```bash
xcrun simctl create "Refrigate-Test" \
  "com.apple.CoreSimulator.SimDeviceType.iPhone-16" \
  "com.apple.CoreSimulator.SimRuntime.iOS-26-0"
```

## Running

1. Launch the app in the simulator or on a device.
2. Enter your Frigate server URL (e.g. `https://frigate.local:5000`).
3. If your server is publicly readable, you'll land on the camera list directly.
4. If it requires auth, enter credentials — Refrigate detects Frigate JWT login or reverse-proxy Basic auth and prompts accordingly.

## What works in Phase 1A

- Connect to a self-hosted Frigate server.
- Auto-detect auth mode (none / JWT / reverse-proxy Basic).
- Persist credentials in Keychain, server identity in UserDefaults.
- Display the list of cameras the server reports, including audio and tracked-object metadata.
- Sign out (clears Keychain + UserDefaults).

## What's coming

- **Plan 1B**: Design system, camera thumbnails, HLS/WebRTC live view, multi-camera grid.
- **Plan 1C**: Events feed, filters, CoreData cache, cold-start prefetch.
- **Plan 2**: Notifier relay service + APNs push notifications.

## Project layout

- `ios/` — SwiftUI app
  - `Refrigate/Frigate/` — typed API client
  - `Refrigate/Storage/` — Keychain + UserDefaults
  - `Refrigate/Features/` — one folder per screen
  - `Refrigate/App/` — entry, routing
- `notifier/` — Go relay service (Plan 2 — not yet started)
- `docs/superpowers/` — design specs and implementation plans
- `.docs/ai/` — handoff state

## License

TBD before public release.
