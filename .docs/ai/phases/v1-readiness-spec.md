# Refrigate v1 Readiness — Spec & Plan

> Authored 2026-06-13 from a 13-agent review workflow (`wf_827b7380-f6d`): 7 source-grounded
> code reviews + 3 competitive dossiers (Scrypted NVR, UniFi Protect, Frigate API) →
> gap-matrix synthesis → adversarial completeness critique → final plan.
> Raw data: `v1-readiness-data.json` (same dir). This is machine-readable planning state.

## TL;DR verdict

Refrigate is a **well-built codebase** (clean Observation/MVVM, layered+testable networking,
serious actor concurrency, ~100 iOS tests + 8 Go packages passing `-race`) that is **not yet a
trustworthy daily-driver v1** — because **nothing in the push or live-streaming path has been
verified on real hardware against the owner's authenticated server**. It's a polished ~v0.8 of the
events/notifications half and a ~v0.4 of the live/recordings half, gated on real-hardware
verification + a focused list of confirmed defects.

Dimension health (1=broken, 5=production-solid):

| Health | Dimension |
|---|---|
| 4/5 | iOS architecture & code quality |
| 4/5 | Go notifier service |
| 3/5 | iOS feature completeness |
| 3/5 | Security & release readiness |
| 3/5 | Test coverage & quality |
| 3/5 | UX, navigation & polish |
| **2/5** | **Live-view & streaming reliability** ← weakest, highest-risk |

## What "solid v1" means

A personal Frigate client the owner trusts every day for the four-part core NVR loop, each
**proven on the real authenticated server + a physical device** (not demo, not simulator, not
roadmap "done" claims):

1. **LIVE** — tap a camera, see a real decoded frame in ~2s, audio on unmute, auto-recover or a
   clear failed+Retry state (never a frozen frame or infinite spinner). LAN and off-LAN.
2. **EVENTS/REVIEW** — fast filterable offline-cached feed where score/label/snapshot are
   **correct**, filters expose the labels the server actually tracks, feed reflects new detections
   without relaunch, each event opens a playable clip, owner can delete a false positive and
   save/share the clip.
3. **RECORDINGS/TIMELINE** — the defining Scrypted/UniFi workflow. True continuous-recording
   (`/vod`) scrubbing is a must **with a conscious owner waiver** — v1 may ship preview-only only if
   the owner explicitly accepts it.
4. **NOTIFICATIONS** — push proven end-to-end on real MQTT + real APNs (sandbox AND production),
   thumbnail loads even on a delayed open, tap deep-links to the event, no silently-dropped alerts.

Plus basic NVR ergonomics (fullscreen/landscape/zoom, live-first detail, consistent iPad layout)
and a release posture (https-by-default + ATS story, cookie+push cleanup on sign-out, single
version source, minimal CI).

**v1 explicitly does NOT need:** multi-camera live wall, two-way audio, PTZ, face/LPR surfacing,
natural-language search, GenAI descriptions, widgets, multi-server. Reliability + polish on the core
loop, verified on real hardware, over breadth.

## Confirmed defects (verified in source, not speculation)

These are the bugs the verification phase must not be run on top of:

- **Event score decoding is wrong** — `FrigateEvent.swift:49-51` reads only top-level
  `top_score`/`score`; modern Frigate puts authoritative confidence in nested `data.top_score`. Event
  Detail shows wrong/zero scores. The passing test is a false negative (synthetic top-level fixture).
- **Filter labels hardcoded** — `RootView.swift:187` hardcodes 6 labels
  (`person,car,dog,cat,bird,bicycle`); if the owner tracks `package`/`license_plate`/custom, the
  filter can never reach them and silently hides detections. Real labels already in
  `Camera.trackedObjects` (`FrigateConfig.swift:36`).
- **Live negotiation timeout is dead code** — the 6s fallback timer only arms when an alternate
  player exists (`StreamCoordinator.swift:43 guard let alternate else return`); Camera Detail passes
  none (`RootView.swift:167`) → a hung handshake spins forever.
- **ICE state changes are an empty stub** — `WebRTCPlayer.swift:322` → a stream that dies after the
  first frame (Wi-Fi→cellular, AP roam, server restart) is never detected; frozen frame, no Retry.
- **`.playing` fires on track-attach, not first frame** — `WebRTCPlayer.swift:264` → a track that
  attaches then never delivers frames reads as healthy (a silent all-clear, worse than a spinner).
- **Audio session never activated** — `AppAudioSessionConfigurator.swift:19` only `setCategory`;
  `setActive` is never called anywhere → remote WebRTC audio likely won't route.
- **Sign-out leaks** — `RootView.swift:128-135` clears Keychain+profile but never
  `HTTPCookieStorage` (JWT cookie persists), and push deregister is fire-and-forget in a detached
  Task (a failed deregister keeps the notifier pushing snapshots to a "signed-out" device).
- **MQTT can drop alerts** — randomized ClientID + default `CleanSession=true`
  (`subscriber.go:23`) → any alert published during a notifier reconnect/restart is silently lost.
- **Snapshot cache is ephemeral** — in-memory, 10-min TTL (`cache.go`/`main.go:52`) → notifier
  restart or a push opened >10 min later 404s in the NSE → text-only notification.
- **Empty-detections alerts deep-link to nothing** — `dispatcher.go:75,155` produce no thumbnail
  AND no eventId when detections is empty at alert onset.
- **http:// default + no ATS** — `ConnectionViewModel.swift:97` prepends `http://` and there's no
  `NSAppTransportSecurity` dict → ATS hard-blocks plaintext to a public host: a confusing first-run
  connection failure for "type my hostname", and it blocks off-LAN verification.
- **Dependency graph rebuilt every render** — `RootView.swift:45-49` reconstructs
  `ThumbnailService` (an actor with an image cache) on every body pass, defeating its cache.
- **Version mismatch** — `Info.plist` hardcodes `1.0/1`, overriding `project.yml` `0.1.0`.

## Recommended phases (today → v1)

Each phase is independently shippable/verifiable. Ordering is deliberate: verify-what-exists and the
cheap correctness/connectivity fixes come first so verification isn't run against known-wrong
surfaces.

- **Phase 0 — Ground-truth verification [M]** — fold in the prereq fixes (score decode, filter
  labels, https+ATS) FIRST, then run the push smoke *exercising the real failure modes* (delayed
  open / motion-only / empty-detections, sandbox AND production), on-device WebRTC decoded-frame +
  audio-on-unmute (LAN + off-LAN), and the authenticated Camera Detail Timeline smoke. Record every
  failure as a located task.
- **Phase 1 — Live-view reliability hardening [L]** — ICE-state observation → `.failed`; gate
  `.playing` on real first frame; fallback-independent negotiation deadline; activate audio on first
  unmute; scenePhase teardown; bounded auto-reconnect. *Off-LAN is descoped (LAN-only v1), so keep
  STUN-only + document LAN-only, and reconnect is safe on `.failed` without a TURN decision.*
  Device-manual-verify each (no simulator net).
- **Phase 2 — Events correctness + management + ergonomics [L]** — live-updating feed; fullscreen +
  landscape + zoom for live + clip; delete-false-positive; durable clip share; default detail to Live.
- **Phase 3 — Notification reliability + delivery semantics [L]** — MQTT stable ClientID +
  `CleanSession(false)` + QoS1 (or documented at-most-once) **with a reconnect-window delivery
  test**; bound snapshot-fetch latency + de-serialize fan-out; persist snapshots; handle empty
  detections; thread-id grouping + CollapseID. PushManager/APNs/MQTT-glue tests land **with** the code.
- **Phase 4 — UX consistency + cookie/deregister + version + CI [M]** — clear cookies + gate
  deregister on sign-out; Cameras→NavigationSplitView; global tint; version single-source; GitHub
  Actions (make test + notifier-test + go vet).
- **Phase 5 — TestFlight/App-Store ceremony [M]** *(REQUIRED — distribution = TestFlight)* —
  PrivacyInfo.xcprivacy; ITSAppUsesNonExemptEncryption=false; Keychain `.whenUnlockedThisDeviceOnly`;
  clean upload validation.
- **Phase 6 — Continuous-recordings timeline [XL]** *(REQUIRED in v1 — owner chose parity)* — `/vod`
  HLS + range clip.mp4 FrigateClient methods; wire a recordings player so scrub seeks real footage;
  optional has-footage shading. The single biggest gap vs Scrypted/UniFi; the largest effort. Verify
  smooth scrubbing on device under auth.

## Gap matrix — must/should (full matrix in v1-readiness-data.json; counts: 18 must / 15 should / 14 could / 7 won't)

Legend: status = Refrigate today (verified in code) · ✓/✗ = Scrypted / UniFi has it · API = Frigate supports.

| Pri | Feature | Status | S | U | API |
|---|---|---|---|---|---|
| must | Single-camera low-latency live view | partial (never decoded on HW) | ✓ | ✓ | yes |
| must | Live failure detection / stale-stream recovery | missing (ICE stub) | ✓ | ✓ | yes |
| must | Live negotiation/stall timeout | missing (dead code) | ✓ | ✓ | yes |
| must | Live audio (activate/deactivate session) | partial (never setActive) | ✓ | ✓ | yes |
| must | Event/detection review feed | **done** | ✓ | ✓ | yes |
| must | Event detection score correctness | missing (bug) | ✓ | ✓ | yes |
| must | Smart detection filtering (labels) | partial (hardcoded six) | ✓ | ✓ | yes |
| must | Continuous recordings + timeline scrub | partial (preview only) | ✓ | ✓ | yes |
| must | Camera Detail Timeline verified under auth | partial (demo-only) | ✓ | ✓ | yes |
| must | Rich push w/ thumbnail + deep-link | partial (unverified on HW) | ✓ | ✓ | yes |
| must | Notification delivery reliability | partial (can drop alerts) | ✓ | ✓ | yes |
| must | Fullscreen / landscape / pinch-zoom | missing | ✓ | ✓ | yes |
| must | Secure remote access (auth refresh, TLS) | partial (off-LAN unverified) | ✓ | ✓ | yes |
| must | Connection https default + ATS + cert guidance | missing | ✓ | ✓ | yes |
| must | Sign-out clears cookie + completes deregister | missing | ✓ | ✓ | yes |
| must | Version single-source + CI | missing | — | — | — |
| must | Privacy manifest *(if TestFlight/App Store)* | missing | — | — | — |
| must | Export-compliance key *(if TestFlight/App Store)* | missing | — | — | — |
| should | Automatic bounded reconnect on drop | missing | ✓ | ✓ | yes |
| should | App-background / scenePhase teardown | missing | ✓ | ✓ | yes |
| should | Remote-access ICE (TURN) story | partial (STUN only) | ✓ | ✓ | yes |
| should | Faster grid tiles (feels live) | partial (10s poll) | ✓ | ✓ | yes |
| should | Camera offline / stream-down indicator | missing | ✓ | ✓ | yes |
| should | Live-updating events feed | missing | ✓ | ✓ | yes |
| should | Event read/unread/seen state | missing | ✓ | ✓ | partial |
| should | Event management: delete false positive | missing | ✓ | ✓ | yes |
| should | Clip download/export to Photos/Files | missing | ✓ | ✓ | yes |
| should | Alert-path latency / head-of-line blocking | missing | ✓ | ✓ | yes |
| should | Snapshot thumbnail durability | missing | ✓ | ✓ | n/a |
| should | Notification grouping (per-camera stacking) | missing | ✓ | ✓ | n/a |
| should | Camera detail defaults to Live | missing | ✓ | ✓ | yes |
| should | Consistent iPad navigation across tabs | partial | ✓ | ✓ | yes |
| should | Global accent tint | missing | ✓ | ✓ | n/a |

## Owner decisions — RESOLVED 2026-06-13

**Scope-gating (answered):**
1. **Recordings scrubbing → REQUIRED in v1.** True `/vod` recorded-footage scrubbing is in the v1
   tag for genuine Scrypted/UniFi parity. Phase 6 (XL) is a hard v1 phase, not a fast-follow.
2. **Distribution → TestFlight / App Store.** Phase 5 (PrivacyInfo.xcprivacy + export-compliance) is
   a HARD gate, not deferrable.
3. **Off-LAN live → LAN-only for v1.** Live WebRTC video is scoped LAN-only and documented; off-LAN
   you still get events/snapshots/timeline over the https proxy. Consequences: the TURN/ICE story is
   **WON'T for v1** (keep STUN-only, document LAN-only), and auto-reconnect is no longer gated on a
   TURN decision (simpler — reconnect on `.failed` is safe because off-LAN isn't a supported live path).
4. **Deferred breadth → all stay post-v1.** No multi-camera live wall, two-way audio, PTZ, or
   face/LPR surfacing in v1.

**Behavioral defaults (accepted; any phase may override with owner sign-off):**
- Notification delivery: **at-least-once** (persistent session + QoS1).
- Motion-only/empty-detection alert: push deep-links to the **camera** as fallback.
- Snapshot durability: **persist to SQLite** so thumbnails survive restart/late open.
- Live-updating feed: **foreground poll timer** for v1 (MQTT/WS consumer post-v1).
- Read/unread state: **include in v1** (schema decision; cheaper now than retrofitted).
- Notification grouping + unread badge: **include** (nearly free; wire the unused `.badge` permission).
- Event management v1 minimum: **delete false-positive + durable clip save** (retain/favorite +
  `/api/export` post-v1).
- `/snapshot` endpoint security: keep **nonce-only** as a documented risk for v1 (signed token if
  port 8080 is exposed to the internet).
