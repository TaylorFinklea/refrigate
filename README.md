# Refrigate

A native iOS / iPadOS client for [Frigate NVR](https://frigate.video) with
first-class push notifications and a hand-tuned UI — plus a Home Assistant
add-on that relays Frigate alerts to it.

> **Status:** v0.1 "Daily Driver" shipped (connect, live view, events feed).
> v0.2 "Notifications" is code-complete — APNs push, deep-links, and the
> notifier add-on — pending end-to-end verification on a physical device.

## Why

Frigate's web UI is good, but its PWA notifications are weak on iOS. Refrigate
replaces the mobile experience with a native app:

- Rich push notifications with the detection snapshot on the lock screen.
- Tap a notification to deep-link straight to that event.
- Sub-second live latency via WebRTC (go2rtc), with snapshot fallback when live transport is unavailable.
- Native iPad layouts from the same codebase.
- No cloud, no analytics — connects directly to your self-hosted Frigate.

## Two parts

| Component | What it is |
|-----------|------------|
| `ios/` | The SwiftUI app for iPhone and iPad. |
| `notifier/` | A Home Assistant add-on (Go service) that subscribes to Frigate's MQTT, and on each alert sends an APNs push with the snapshot. |

Push notifications need a server-side sender (APNs requires server
credentials), so the notifier runs alongside Frigate; the app registers its
device token with it. See [`notifier/DOCS.md`](notifier/DOCS.md) for the add-on.

## Running your own copy

Refrigate is tied to one Apple Developer account — there is no shared push
relay. To run your own, **fork the repo and re-base it onto your own Apple
account**: a `rebrand.sh` script swaps the bundle identifiers, and
**[FORKING.md](FORKING.md)** walks through the Apple Developer portal setup,
the build, and standing up your own notifier add-on. Budget about an hour.

Working with an AI coding agent? Point it at the repo and say *"set up the
fork for this"* — the [`set-up-fork`](.claude/skills/set-up-fork/SKILL.md)
skill drives the whole process.

## Building the app

You'll need:

- Xcode 26 or later (iOS 18 deployment target)
- [xcodegen](https://github.com/yonaskolb/XcodeGen) — `brew install xcodegen`
- [xcbeautify](https://github.com/cpisciotta/xcbeautify) — `brew install xcbeautify`
- An iOS simulator named `Refrigate-Test` (or edit `Makefile`'s `DEST`)

```bash
make generate    # generates ios/Refrigate.xcodeproj from project.yml
make test        # builds and runs the test suite
make build       # builds the app target
```

To create the default simulator:

```bash
xcrun simctl create "Refrigate-Test" \
  "com.apple.CoreSimulator.SimDeviceType.iPhone-16" \
  "com.apple.CoreSimulator.SimRuntime.iOS-26-0"
```

Push notifications additionally need an Apple Developer account: the Push
Notifications and App Groups capabilities on the `dev.finklea.refrigate` App ID,
and an APNs auth key. For device builds, set your Apple Team ID in the
environment before `make generate` — `export DEVELOPMENT_TEAM=XXXXXXXXXX`;
`ios/project.yml` reads it, so the ID is never committed.

## The notifier add-on

`notifier/` is a Home Assistant add-on, and this repository is a custom add-on
repository. In Home Assistant:

1. **Settings → Add-ons → Add-on Store → ⋮ → Repositories** — add
   `https://github.com/TaylorFinklea/refrigate`.
2. Install **Refrigate Notifier**, configure it, and start it.

The Go service is configured by environment variables and can also run as a
plain container outside Home Assistant. Full configuration reference and the
Apple Developer prerequisites are in [`notifier/DOCS.md`](notifier/DOCS.md).

```bash
make notifier-test     # go test ./...
make notifier-image    # docker build the add-on image
```

## Project layout

- `ios/` — the SwiftUI app
  - `Refrigate/Frigate/` — typed Frigate API client
  - `Refrigate/Streaming/` — WebRTC live view + media playback primitives
  - `Refrigate/Events/` — SwiftData event cache
  - `Refrigate/Push/` — APNs registration, deep-link routing
  - `Refrigate/Features/` — one folder per screen
  - `RefrigateNotificationService/` — Notification Service Extension
- `notifier/` — the Home Assistant add-on (Go module `refrigate-notifier`)
- `docs/superpowers/` — design specs and implementation plans
- `.docs/ai/` — cross-session handoff state

## License

[MIT](LICENSE) © Taylor Finklea
