# Camera detail → unified Apple-Home surface (live + recorded, bottom scrubber)

Owner-chosen design (hdeck pick): **Option B — faithful Apple Home**. The bottom
timeline strip drives the MAIN surface between live and recorded.

## Goal
- Drop the Timeline/Live tab Picker. One surface, **live by default**.
- A bottom **footage scrubber** is always present (zoom/pan/tap), reusing
  `ZoomableScrubber`.
- Tap/seek the strip → main surface switches to **recorded** HLS playback at that
  wall-clock time (reuse `RecordedPlayer` + `RecordedPlayerLayer`).
- A **LIVE pill** on the surface returns to live.
- Restore the **"updated Ns ago" badge** (`ThumbnailUpdateBadge`) on the live
  surface — it exists + is tested but is wired into no view today.

## Reuse (verified, exact)
- `RecordedPlayer(vodURL:windowStart:windowEnd:)` — HLS, `seek(to: Date)`,
  `currentFraction`, `togglePlayPause()`, `stop()`. (Timeline/RecordedPlayer.swift)
- `RecordedPlayerLayer` — bare AVPlayerLayer host; currently **private** in
  SignalRecordedScrubberScreen.swift → extract to its own file (internal).
- `ZoomableScrubber(spans:events:dayRange:defaultSpan:onSeek:)` — zoom/pan/tap,
  renders from pre-merged `FootageSegment`s. (Timeline/Components)
- `FrigateClient.recordings(camera:after:before:) -> [RecordingSegment]` and
  `recordingVODURL(camera:start:end:) -> URL` — single-camera clean.
- `FootageScrubberBuilder.mergeSpans(_:)`, `.windowed(...)` — pure, tested.
- `RefThumbnail(... lastUpdatedAt: Binding<Date?>)` already surfaces snapshot age.

## Plan (each step: build + tests green)
1. **Extract `RecordedPlayerLayer`** to
   `Features/Timeline/Components/RecordedPlayerLayer.swift` (internal); drop the
   private copy. Verify: build.
2. **`ZoomableScrubber` external playhead** — add `var playheadDate: Date? = nil`;
   when set, override `model.playheadFraction`/`playheadIsLive` to track recorded
   playback (else current NOW behavior). Backward-compatible default. Verify: build.
3. **`CameraScrubberViewModel`** (`@MainActor @Observable`,
   Features/CameraDetail) — owns recordings for this camera:
   - `load() async`: `client.recordings(camera.name, dayStart, now)`; empty→`.empty`;
     else `footageSpans = mergeSpans(...)`, `footageWindow = dayStart...now`,
     `.ready`. (direct client call, mirrors CameraTimelineViewModel — no interceptor.)
   - `seek(to:)`: lazily build `player` from `recordingVODURL(...)`, `seek(to:)`.
   - `stopPlayback()`: `player?.stop(); player = nil`.
   - exposes `phase`, `footageSpans`, `footageWindow`, `player`, `windowStart/End`.
4. **Rework `CameraDetailScreen`**:
   - Remove Picker + `CameraDetailMode` usage. Add `enum Surface { live, recorded }`
     `@State surfaceMode = .live`.
   - Main surface: `.live` → existing `liveView` + badge overlay (top-leading,
     `ThumbnailUpdateBadge(updatedAt: lastThumbUpdate)`, `RefThumbnail(... lastUpdatedAt:
     $lastThumbUpdate, refreshInterval: 5)`). `.recorded` → `RecordedPlayerLayer` +
     REC stamp + **LIVE pill** (returnToLive) + failure overlay.
   - Bottom bar by `scrubberVM.phase`: `.ready` → `ZoomableScrubber(... onSeek:
     enterRecorded, playheadDate: recordedPlayheadDate)`; `.loading/.empty/.failed`
     → slim caption (so absence of strip is explained).
   - `enterRecorded(date)`: `viewModel.stop()` (free live decoder) → `scrubberVM.seek(to:date)`
     → `surfaceMode = .recorded`. `returnToLive()`: `scrubberVM.stopPlayback()` →
     `surfaceMode = .live` → `viewModel.start()`.
   - `@AppStorage("timelineDefaultWindowSeconds") defaultWindow = 7200` for span.
   - scenePhase + onAppear/onDisappear: manage live only while `.live`; stop both on disappear.
   - Keep fullscreen-cover + mute (live only).
5. **Tests**: remove obsolete `CameraDetailMode` + its test
   (`cameraDetailModeDefaultsToLive`) since the mode/tabs are gone. Keep
   `ThumbnailTimestampFormatter` tests (badge). Build + full test run green.

## Scope cuts (v1, flag in commit + report)
- **MetadataSection (Status)** is dropped from camera detail (no tab to host it;
  not in the Apple-Home model). Mute + fullscreen remain.
- **Event ticks** on the strip: pass `events: []` for now (footage cells +
  playhead only). Wiring camera events → orange ticks is a fast-follow.
- Recorded **window is fixed at load** (`dayStart…loadTime`), matching the
  existing recorded scrubber. LIVE pill always returns to the live edge.
- Continuous **drag-scrub-while-playing** not in v1; tap-to-seek + pan/zoom cover it.

## Verify
- `xcodebuild -project ios/Refrigate.xcodeproj -scheme Refrigate -destination
  'platform=iOS Simulator,name=iPhone 16' build` → SUCCEEDED.
- `... test` → all green.
- Layout sim-screenshot where the gallery host can render it; live image +
  recorded HLS are **device-verified** (WebRTC can't decode in sim; HLS needs a
  reachable server). Cut TestFlight build only on explicit go-ahead.
