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
- Smoke pass on 2026-06-07:
  - User server `https://frig.finklea.ninja` returned HTTP 401 to unauthenticated `/api/version`; authenticated smoke still pending.
  - Public demo server `https://demo.frigate.video` returned preview metadata arrays with `camera`, `src`, `type`, `start`, `end` for `beach` and `orlando`.
  - 60s preview media succeeded on demo: Orlando MP4 HTTP 200 `video/mp4`, 408782 bytes, 1.115709s; Orlando GIF HTTP 200 `image/gif`, 1529514 bytes, 0.973618s; Beach MP4 HTTP 200 `video/mp4`, 140942 bytes, 0.955318s.
  - AVFoundation loaded the downloaded MP4 (`8.360s`, 1 track); ImageIO decoded the GIF (`70` frames).
  - Simulator app launched with injected demo no-auth profile and loaded the Cameras list with `Beach` and `Orlando` thumbnails.

## Pending

- Smoke on the user's real Frigate server/device:
  - authenticated metadata endpoint and media path
  - Camera Detail Timeline screen navigation/playback on device
  - perceived preview latency with 60-second cap on the user's server
  - Timeline/Live preference across app relaunch
