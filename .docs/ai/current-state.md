# Current State

> Loop-state only. History → `git log`; decisions → `decisions.md`; v1 plan →
> `phases/v1-readiness-spec.md`.

## Branch

`cold-start-thumbnail-cache` (off `in-app-credentials-editor`). **TestFlight build 37** (0.3.0).
Nothing pushed. `main` fast-forwarded LOCALLY to `in-app-credentials-editor` (current notifier, for HA)
— awaiting user `git push origin main`.

## Done this arc (on device unless noted)

- **Recorded playback WORKS** (Frigate `/vod` 503 on huge ranges → bounded ~2h window; AVPlayer HLS
  Authorization-header auth). decisions.md [2026-06-27]. Model B drag-to-scrub scrubber.
- **Scrub preview** (Frigate `preview.mp4`) — full-width, mute applies to recorded too, fast fixed window
  (build-29 zoom-window scaling reverted as wrong + slow). decisions.md [2026-06-24/27].
- **Image zoom** carries across live/recorded/preview + **smooth zoom-to-fill** (geometry `coverScale`,
  double-tap eases to fill) [builds 30–32].
- **Camera groups** — filter cameras by Frigate `camera_groups`; iPhone chip bar (build 33) + iPad toolbar
  menu (build 34), shared persisted selection.
- **NVR-parity Tier-1 [builds 35–37]:** multi-camera live wall (Live toggle on grid), custom-range export
  (save/share clip from scrubber), Review feed tab (`/api/review`, tap → recorded moment).
- **Cold-start cache** (experimental, flag default OFF).

## Pending / open

- [ ] User: test on device — zoom-to-fill, camera groups, live wall (35), export (36), Review tab (37).
- [ ] NVR-parity remaining Tier-1: two-way talk (touches live WebRTC; needs speaker cam), PiP (live = big).
      Tier-2: semantic search, face/LPR, PTZ, zone overlay, system/health, widgets. See roadmap.
- [ ] Queued feature: Frigate-style EXPANDABLE VERTICAL timeline (drag bottom bar up). Mock first.
- [ ] Cherry-pick general fixes onto base `in-app-credentials-editor` (recorded playback, scrubber, zoom,
      camera groups, off-main decode c4e4752). thumbnail-rewind 13ce35d + notifier docs 8211383 already on base.
- [ ] User: `git push origin main` (notifier → HA default branch).
- [ ] Flip root README "notifications pending verification" once a real push lands on device.

## Blockers

None — recorded playback unblocked; `/vod` healthy. (Notifier on-device push setup still pending the user.)
