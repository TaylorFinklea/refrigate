# Current State

> Loop-state only. History → `git log`; decisions → `decisions.md`; v1 plan →
> `phases/v1-readiness-spec.md`.

## Branch

`cold-start-thumbnail-cache` (off `in-app-credentials-editor`). **TestFlight build 26** (0.3.0).
Nothing pushed. `main` fast-forwarded LOCALLY to `in-app-credentials-editor` (current notifier, for HA)
— awaiting user `git push origin main`.

## Done this arc (on device unless noted)

- **Recorded playback WORKS.** Root cause = Frigate `/vod` 503 on huge ranges; fix = bounded ~2h `/vod`
  window (197a620). Also AVPlayer HLS auth = Authorization header (not just cookie) + a URLSession probe
  that surfaced the 503. decisions.md [2026-06-27 recorded-playback].
- **Model B scrubber** — fixed-center drag-to-scrub, clustered ticks, clean playhead line (6ab0b44, 595f53d).
- **Scrub preview** (build 26, d69671e) — low-res motion preview while dragging (Frigate `preview.mp4`).
- **Cold-start cache** (experimental, flag default OFF) — grid renders from disk on launch (fcae67f, 7600188).
- Off-main thumbnail decode (c4e4752); PushManager protocol-seam tests; notifier doc fixes.

## Pending / open

- [ ] User: test build 26 scrub-preview FEEL (paused-seek frames; v1 caveats — `preview.mp4` first-load
      latency, current in-progress hour coverage, wall-clock↔preview time mapping).
- [ ] Queued feature: Frigate-style EXPANDABLE VERTICAL timeline (drag bottom bar up). Mock first.
- [ ] Cherry-pick general fixes onto base `in-app-credentials-editor`: off-main decode (c4e4752),
      Model B scrubber, recorded-playback fixes, scrub preview. (thumbnail-rewind 13ce35d + notifier docs
      8211383 already on base.)
- [ ] User: `git push origin main` (notifier → HA default branch).
- [ ] Flip root README "notifications pending verification" once a real push lands on device.

## Blockers

None — recorded playback unblocked; `/vod` healthy. (Notifier on-device push setup still pending the user.)
