# Camera Detail Timeline — implementation report

**Status:** code implemented; real-server/device smoke pending

## Shipped

- Camera Detail now has persisted `Timeline` / `Live` modes; clean installs default to `Timeline`.
- Timeline mode opens on the current local day near now and does not start WebRTC until the user switches to `Live`.
- Timeline hero loads stitched Frigate previews through authenticated `FrigateClient` media requests.
- Preview format probing tries remembered MP4/GIF first, falls back to the other format, and only remembers a format after success.
- Timeline lane shows Frigate preview metadata blocks when available, falling back to same-camera cached event ranges.
- Event markers show label/sub-label chips; selecting one or committing the scrubber plays a capped old-to-new preview range.
- Date controls move day scope and reload metadata/initial preview.

## Verification

- Red tests first failed on missing preview/timeline types.
- `make test` green after implementation: 95 tests.

## Pending

- Smoke on the user's real Frigate server/device:
  - metadata endpoint shape and auth path
  - MP4 playback vs GIF fallback
  - perceived preview latency with 60-second cap
  - Timeline/Live preference across app relaunch
