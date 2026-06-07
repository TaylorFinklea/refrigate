# Camera Detail Timeline — spec

**Status:** implemented; real-server/device smoke pending
**Authored by:** Codex, agreed with user via harness-deck 2026-06-06
**Predecessor:** Camera browser polish complete on branch `in-app-credentials-editor`; Camera Detail currently has WebRTC live + snapshot fallback, and Event Detail has snapshot + manual clip playback.

## Goal

Add a first-class Camera Detail Timeline review mode focused on fast stitched motion previews, so the user can inspect what changed without opening full recordings.

This is the first slice of the broader Scrypted/Unifi-like review workflow. It deliberately starts per-camera inside Camera Detail rather than adding a top-level multi-camera timeline.

## User-approved product decisions

1. **Entry point** — Camera Detail Timeline first, not a dedicated Timeline tab and not Event-adjacent first.
2. **Live / Timeline behavior** — Camera Detail has Live and Timeline modes; remember the last selected mode, defaulting to Timeline.
3. **Scrub / jump behavior** — jumping or scrubbing plays a stitched transition preview from old playhead to new playhead.
4. **Timeline lane** — first version shows events + motion; add recording-aware lane later.
5. **Preview media strategy** — adaptive probe and remember; choose the best working preview format for this server/device path.
6. **Range behavior** — exact old-to-new preview when short; for larger jumps, cap near the destination.
7. **Default time scope** — current local day, anchored near now.

## Current app context

- `CameraDetailScreen` owns the live camera experience and already displays a polled latest snapshot behind WebRTC.
- `FrigateClient` already builds camera snapshot, WebRTC, event snapshot, and event clip URLs.
- `EventsListScreen` and SwiftData `CachedEvent` already provide cached events by camera/time after event sync.
- `EventDetailScreen` downloads event snapshots and plays full event clips through `ClipPlayer`; simulator clip decoding is still unreliable for high-resolution camera footage.

## Frigate API surfaces

Use documented Frigate preview endpoints as the source of stitched preview media:

- Camera range preview GIF: `GET /api/<camera>/start/<start_ts>/end/<end_ts>/preview.gif`
- Camera range preview MP4: `GET /api/<camera>/start/<start_ts>/end/<end_ts>/preview.mp4`
- Camera preview metadata for a time range: `GET /api/preview/<camera>/start/<start_ts>/end/<end_ts>`
- Event preview GIF, later event-detail follow-up: `GET /api/events/<event_id>/preview.gif`

Implementation verified the current OpenAPI response shape as `camera`, `src`, `type`, `start`, and `end`; live-server/device smoke is still required before calling the feature ready.

## Screen design

Camera Detail gains a compact mode control for `Live` and `Timeline`.

- Store selected mode in app storage so the last mode persists across camera opens and app launches.
- First-run default is Timeline.
- Live mode remains the current WebRTC + snapshot fallback experience.
- Timeline mode replaces the live hero with a stitched preview player and a same-camera timeline lane.

Timeline mode layout:

- Hero media area: preview player, loading state, friendly failure state, and "retry" affordance.
- Timeline lane: horizontal current-day scale with playhead, event markers/labels, and motion/preview availability blocks.
- Date controls: current day label and previous/next day affordances are allowed; first view opens today with playhead near now.
- Event markers should distinguish labels/sub-labels where cached event data has them.

## Interaction model

- Opening Timeline sets playhead near now for the selected camera/day.
- Tapping or dragging to a new point cancels any in-flight preview request.
- If the old-to-new range is within the cap, request that exact range.
- If it exceeds the cap, request a capped destination-side segment.
- Initial cap: 60 seconds unless real-server testing shows Frigate preview generation is too slow.
- A no-preview response should not break the timeline; show a useful empty state and keep the lane interactive.

## Media loading model

Add a small preview-loading boundary rather than embedding network and playback logic in SwiftUI views.

Responsibilities:

- Build preview URLs through `FrigateClient`, following existing URL-builder patterns.
- Probe MP4/GIF on first use for the server/device path.
- Remember the working format preference.
- Fall back to the other format when the preferred format fails.
- Cancel stale requests when the playhead moves again.
- Surface states: idle, loading, playing, failed, unavailable.

Do not force this through the existing event `ClipPlayer` without first checking whether Frigate preview MP4s share the same AVFoundation quirks as full event clips. The plan should verify with a focused playback spike or tests before choosing reuse vs a new player.

## Data model

First version:

- Event markers come from cached `CachedEvent` rows for the selected camera and day.
- Motion/preview availability should come from Frigate preview metadata if available and useful.
- If preview metadata is missing or too sparse on the user's server, fallback to event-derived availability for the first cut and leave a roadmap caveat.

Later:

- Recording-aware lane adds continuous recording coverage and should share the same timeline layout without replacing events/motion markers.
- Event Detail animated hero can reuse the preview-player boundary with `/api/events/<event_id>/preview.gif`.

## Error handling

- Preview load cancellation is normal during scrubbing; do not surface it as an error.
- Unauthorized/credential errors should reuse the app's existing friendly auth copy and Settings credential-update path.
- Transport/server failures should show a compact retry state in the hero and keep the timeline controls usable.
- If neither MP4 nor GIF works, remember nothing permanent; allow later retries.

## Testing expectations

Unit tests:

- Range math: exact short jumps, capped long jumps, destination-side cap.
- Day scope: today bounds, previous/next day bounds, near-now initial playhead.
- Format preference: successful probe persists, failed preferred format falls back, total failure reports unavailable.
- Event filtering: selected camera/day returns only relevant markers.

Integration/UI tests where feasible:

- Camera Detail default mode is Timeline.
- Switching Live/Timeline persists.
- Moving playhead cancels stale preview loads and requests the new capped range.
- No-preview and server-error states keep the lane interactive.

Verification commands:

- `make test`
- Real-device/server smoke test for MP4/GIF preview playback and metadata shape before calling the feature ready.

## Out of scope for first implementation

- Top-level Timeline tab.
- Multi-camera synchronized timeline.
- Recording-aware lane and full recording playback.
- Event Detail animated hero.
- Export/share of preview GIF/MP4.
- Editing Frigate retention/recording settings.

## Acceptance criteria

- Camera Detail opens in Timeline mode by default on a clean install.
- User can switch to Live and back; choice persists.
- Timeline shows the selected camera's current local day anchored near now.
- Events + motion lane appears using available cached events and preview metadata/fallback data.
- Jumping the playhead plays a stitched old-to-new transition preview with capped destination-side behavior for large jumps.
- Preview format probing chooses and remembers a working MP4/GIF strategy, with fallback.
- Failures are friendly and recoverable.
- `make test` green.
- Real-server smoke test confirms at least one camera preview path works before marking the phase complete.
