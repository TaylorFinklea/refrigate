# Refrigate — agent guide

Refrigate is a native iOS client for [Frigate NVR](https://frigate.video) plus
a Home Assistant notifier add-on. See `README.md` for the overview.

## Setting up a fork

If you've been pointed at this repo and asked to **"set up the fork"** — re-base
it onto the user's own Apple Developer account — follow the procedure in
[`.claude/skills/set-up-fork/SKILL.md`](.claude/skills/set-up-fork/SKILL.md).
It is plain step-by-step instructions, not tied to any particular harness.
[`FORKING.md`](FORKING.md) is the matching human-facing guide.

## Development commands

- `make generate` — regenerate the Xcode project from `ios/project.yml` (the
  generated `.xcodeproj` is gitignored).
- `make test` — build and run the iOS test suite.
- `make build` — build the app for the simulator.
- `make notifier-test` — the Go notifier's unit tests.
- `make notifier-image` — build the notifier's Home Assistant add-on image.

## Layout

- `ios/` — the SwiftUI app (`Refrigate/`) and its Notification Service
  Extension (`RefrigateNotificationService/`).
- `notifier/` — the notifier, packaged as a Home Assistant add-on (Go module).
- `docs/superpowers/`, `.docs/ai/` — design specs, implementation plans, and
  cross-session handoff notes from development.
