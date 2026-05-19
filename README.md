# Refrigate

A native iOS / iPadOS client for [Frigate NVR](https://frigate.video) with first-class push notifications and a hand-tuned UI.

> Status: design phase — see [`docs/superpowers/specs/2026-05-18-refrigate-design.md`](docs/superpowers/specs/2026-05-18-refrigate-design.md) for the v1 spec.

## Why

Frigate's web UI is good, but its PWA notifications are weak on iOS. Refrigate replaces the mobile experience with a native app:

- Rich push notifications with snapshot previews and actions.
- Sub-second live latency via WebRTC (go2rtc).
- Native iPad layouts from the same codebase.
- No cloud, no analytics — connects directly to your self-hosted Frigate.

## Components

- `ios/` — SwiftUI app (Phase 1 in progress).
- `notifier/` — Go relay service that bridges Frigate's MQTT events to APNs (Phase 2).

## Building

Phase 1 implementation has not started. See the design doc for the planned approach.
