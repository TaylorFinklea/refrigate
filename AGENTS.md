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

## Task tracking — beads (`bd`)

This repo's backlog / "what to work on next" is tracked in **beads** (`bd`), a dependency-aware issue tracker — not a markdown TODO. Local stealth install: `.beads/` is git-excluded; nothing is committed.

Agent loop (harness-agnostic — `bd` is just a CLI):
- `bd ready` — priority-sorted, dependency-aware queue of unblocked work (`--json` for scripting; `bd ready --claim --json` claims the top item atomically).
- `bd show <id>` — detail before starting.
- `bd update <id> --claim` — set in_progress + assignee atomically.
- Run the repo's build/test, then `bd close <id> --reason "…"`.
- `bd create "Title" -t task -p 2 -d "…"` — file new or mid-task-discovered work; `bd dep add <a> <b>` records `<a>` is blocked-by `<b>`.

beads owns ONLY the backlog/ready-queue. Rationale/ADRs → `.docs/ai/decisions.md`, multi-session design → `.docs/ai/phases/*` (markdown prose; create as the project grows). Part of a cross-repo beads pilot (2026-06-30); see chezmoi-config `.docs/ai/phases/beads-pilot-spec.md`.
