# Decisions

> Architecture decision records. Append-only — one entry per decision.

## [2026-05-18] Full Native (no WKWebView fallback)

**Context**: Building an iOS client for Frigate that needs both feature parity with the web UI and Scrypted-grade UI polish.

**Decision**: Build the app as fully native SwiftUI. Every Frigate feature surfaced in the app gets a native implementation. No WKWebView shim for power-user config screens.

**Alternatives considered**:
- *Wrap-only* (pure WKWebView shell + native notifications) — fastest to ship, doesn't solve the UI polish goal.
- *Hybrid* (native shell + WebView for config) — fastest path to feature parity, but introduces hybrid seams the user wants to avoid.

**Rationale**: User explicitly chose this approach during brainstorming on 2026-05-18 after weighing trade-offs. Scope risk is managed by strict phasing (Phase 1 covers daily use; advanced config deferred to Phase 5). The Frigate web UI remains accessible from any browser as a power-user escape hatch during the long tail of phases.

## [2026-05-18] Standalone notifier service in Go

**Context**: Frigate has no native APNs support, but the project's primary motivator is first-class push notifications.

**Decision**: Push notifications will be delivered by a small Go service (`notifier/`) that the user runs alongside Frigate. It subscribes to Frigate's MQTT, fetches snapshots, and sends APNs.

**Alternatives considered**:
- *Lean on ntfy / Pushover / Frigate Notifier* — faster setup but less control over rich payloads, no actionable categories.
- *Embed relay in the iOS app via background fetch* — Apple's background limits make this unreliable for security alerts.

**Rationale**: A relay is required regardless because APNs needs server-side credentials. A standalone service can be updated without an App Store gate, has no cloud dependency, and supports rich notification payloads with snapshots and action buttons. Go was chosen for single-binary deployment and mature MQTT + APNs libraries.

## [2026-05-19] WebRTC signaling: go2rtc WebSocket, not WHEP POST

**Context**: Plan 1B's WebRTC live-view path needed to actually work against a real Frigate server (`frig.finklea.ninja`). The spec assumed WHEP-style POST to `/live/webrtc/api/webrtc?src=<camera>`.

**Decision**: WebRTC signaling goes through go2rtc's WebSocket endpoint at `wss://<host>/live/webrtc/api/ws?src=<camera>` with JSON messages of shape `{"type":"webrtc/offer","value":"<SDP>"}`, `{"type":"webrtc/answer","value":"<SDP>"}`, and `{"type":"webrtc/candidate","value":"<candidate-string>"}`. ICE candidates exchanged in both directions; remote video track attached when the receiver fires `didAdd rtpReceiver`.

**Alternatives considered**:
- *WHEP POST to `/live/webrtc/api/webrtc?src=`* — actual response from Frigate's nginx is 405 because that path serves the web UI HTML, not the go2rtc API.
- *WHEP POST to `/api/go2rtc/webrtc?src=`* — returned 401 unauth (path exists somewhere), never tested with auth; would have been a quick win if it worked but riskier than the known-working WebSocket path.
- *Fall back to high-rate snapshot polling for "live"* — works without WebRTC but loses sub-second latency and audio.

**Rationale**: Frigate 0.14+ proxies go2rtc's WebSocket signaling at `/live/webrtc/api/ws`. The WHEP endpoint may exist on bare go2rtc but isn't exposed by Frigate's nginx config. The web UI itself uses the WebSocket path, so it's the path we know works against any 0.14+ install.

## [2026-05-19] AVPlayer cookie attach via AVURLAssetHTTPHeaderFieldsKey

**Context**: HLS playback against an authenticated Frigate server returned 401 because AVPlayer doesn't share `HTTPCookieStorage.shared` with `URLSession`. The default URL stack AVPlayer uses ignores app-level cookie storage.

**Decision**: Build an `AVURLAsset` with a `Cookie` header pulled from `HTTPCookieStorage.shared.cookies(for: url)`, passed via the `AVURLAssetHTTPHeaderFieldsKey` option dictionary.

**Alternatives considered**:
- *Register a custom `URLProtocol`* — AVPlayer's internal loader bypasses registered URL protocols.
- *Implement `AVAssetResourceLoaderDelegate`* — works but is significantly more code and complicates segment loading.

**Rationale**: The header-injection approach is the documented, supported path. The `decisions.md` note is here so the next developer touching media playback doesn't waste a day re-discovering this. HLS itself isn't actually used by live view on Frigate 0.14+ (no HLS endpoint exposed for live), but the pattern applies to any future AVPlayer-based playback (event clip preview in Plan 1C, recording playback in Plan 3).

## [2026-05-20] Notification Service Extension relaxes strict concurrency to `minimal`

**Context**: The project enforces `SWIFT_STRICT_CONCURRENCY: complete` with `SWIFT_TREAT_WARNINGS_AS_ERRORS: YES` across all targets — a stated project constraint ("strict Swift concurrency from day one"). Plan 2B adds a `RefrigateNotificationService` Notification Service Extension whose only job is to download the alert snapshot and attach it.

**Decision**: The `RefrigateNotificationService` target — and only that target — sets `SWIFT_STRICT_CONCURRENCY: minimal` in `project.yml`. The app and test targets keep `complete`.

**Alternatives considered**:
- *Mark `NotificationService` `@MainActor`* — `UNNotificationServiceExtension` is not `@MainActor` in the SDK, so a `@MainActor` override of `didReceive` is not reliably legal; unverified.
- *Restructure the download to avoid the capture* — `UNNotificationServiceExtension` is inherently a stored-mutable-state class (`contentHandler`, `bestAttemptContent`); any async download completion captures the non-`Sendable` instance and the non-`Sendable` `UNMutableNotificationContent`. There is no clean `complete`-mode formulation.

**Rationale**: A Notification Service Extension is ~50 lines of system-invoked glue; Apple's own template ships with zero concurrency annotations and would not compile under `complete`. The "strict concurrency from day one" constraint is about *our* logic, all of which (the `Push/` package, unit-tested) stays under `complete`. Relaxing one system-shim target is the pragmatic carve-out — the alternative is fighting the type system over code that always runs single-threaded on the extension's main thread anyway.

## [2026-05-21] Notifier ships as a Home Assistant add-on

**Context**: The Phase 2 spec planned the notifier as a standalone container dropped into Frigate's `docker-compose.yml`. The user runs Frigate as a Home Assistant add-on and wants the notifier installed the same way.

**Decision**: `notifier/` is a Home Assistant add-on. It carries `config.yaml` (the add-on manifest + options schema), `run.sh` (maps the Supervisor's `/data/options.json` to the Go binary's env vars and discovers HA's MQTT broker), and a `Dockerfile` whose runtime stage is `alpine` — a shell + `jq` + `curl` for `run.sh` — rather than `distroless/static`. A `repository.yaml` at the repo root makes the whole repo a custom HA add-on repository, so it installs through the add-on store like the Frigate add-on.

**Alternatives considered**:
- *Keep the docker-compose container* — works, but is a second deployment surface the user doesn't want; Frigate-in-HA users expect add-ons.
- *Distroless runtime + a Go-side `options.json` reader* — keeps the minimal image, but reimplements Supervisor option/MQTT-service handling in Go for one deployment target. `run.sh` + `jq` leaves the Go service untouched (still pure env-var config).
- *HA base image + bashio* — the idiomatic base, but pins HA-base-image versions; plain `alpine` + `jq`/`curl` is self-contained and queries the Supervisor API directly.

**Rationale**: The Go service is unchanged — it still takes env-var config and runs anywhere; `run.sh` is a thin adapter. The notifier's HTTP API stays on a mapped port (not HA Ingress) because the iOS app and its Notification Service Extension are not Home-Assistant-authenticated and must reach `/devices` + `/snapshot` directly through the user's reverse proxy.

## [2026-05-22] Refrigate stays self-hosted; others fork rather than use a hosted relay

**Context**: APNs requires a server-side sender that holds the app developer's key. For anyone other than the author to use Refrigate, there are two models: each person runs their own notifier under their own Apple Developer account (fork model), or the author runs a central relay holding their key and ships one app on the App Store (relay model — what Home Assistant does, funded via Nabu Casa).

**Decision**: Refrigate stays a self-hosted, build-your-own project. The repo is open source (MIT); other people fork it and re-base it onto their own Apple Developer account — there is no hosted relay and no App Store distribution. `scripts/rebrand.sh` swaps the bundle identifiers and `FORKING.md` documents the rest, making a fork roughly a one-hour task.

**Alternatives considered**:
- *Run a hosted relay + App Store app* — gives others a frictionless experience, but converts a finishable project into an indefinite, unpaid operational + support + liability commitment for a security-notification service, and breaks the project's "no cloud component" principle.

**Rationale**: A relay is a perpetual operational burden best carried by a funded organization, not a solo hobbyist. The community's need is already served by the HA Companion app + Frigate notification blueprints; Refrigate's value is a nicer native app, which the fork model delivers without the author operating anything. The decision is deliberately reversible — a relay can be added later if real demand appears; un-shipping a security service people depend on is not reversible. **Future agents: do not propose building a relay or a hosted backend unless the user reopens this.**

## [2026-05-30] M2 hardening — split entitlements, opaque snapshot nonce, larger notifier refactor

**Context**: Pre-phone-verification bug sweep (`wf_0e4a13b1-c3f`) surfaced 130 confirmed findings spanning iOS, Go notifier, HA add-on, security. User picked the most aggressive scope for each fork ahead of the M2 device verification: split entitlements over runtime entitlement-parsing, opaque event-ID + per-event nonce over secret-on-/snapshot, larger notifier refactor over minimal patches, and bundle-everything-pre-phone over staged.

**Decision**: Landed the full critical + high + reliability fix set in one 8-commit pass on `main` before TestFlight verification. See `.docs/ai/phases/m2-hardening-spec.md` for the per-commit breakdown and `.docs/ai/current-state.md` for the resulting build state.

**Rationale**: The aps-environment hardcoding alone would have silently broken pushes on TestFlight, wasting at least one round-trip with a confusing failure. Bundling the related reliability fixes (PushManager state machine, NSE timeout, snapshot cache hardening, APNs SendResult, HTTP server timeouts) means the first physical-device test is exercising the final intended behavior, not a known-degraded version.

**Explicitly deferred** to Phase 2 (post-phone verification): iPad NavigationSplitView, ConnectionScreen test-connection action, SettingsScreen test/retry affordances (other than the openSettings CTA), EventsListScreen loading vs empty, EventDetailScreen ShareLink + retry, HLS Cookie refresh on mid-stream relogin, Liquid Glass adoption. These are all UX/edge-case improvements that benefit from real-device observation before being implemented.

## [2026-06-02] Pre-emptively declare both iOS privacy keys and an explicit Refrigate scheme

**Context**: First iPad launch crashed with `__abort_with_payload` from WebRTC's `signaling_thread` / `caulk.messenger.shared:high` — iOS terminates any process that touches `AVAudioSession` in `playAndRecord` mode without `NSMicrophoneUsageDescription`. Stasel/Google's `RTCPeerConnectionFactory` configures playAndRecord on init regardless of whether you ever `setActive(true)` or add a recording transceiver. Receive-only transceivers don't change this. Separately, while verifying the fix, `make test` (which runs `xcodebuild ... -scheme Refrigate`) failed because the host's `xcodegen` 2.45.4 doesn't write `Refrigate.xcscheme` for app targets even though it lists them in `xcschememanagement.plist` — earlier sessions only worked because Xcode had been opened locally and Xcode auto-saved the scheme into `xcuserdata` (which `make clean`/regen wipes).

**Decision**: Two pre-emptive additions to `project.yml`:
1. `info.properties.NSMicrophoneUsageDescription` (the actual crash blocker) and `info.properties.NSLocalNetworkUsageDescription` (a near-future blocker — iOS 14+ silently blocks RFC1918 connections without it, and the documented setup uses `http://192.168.1.42:5000` as the canonical LAN example).
2. An explicit `schemes.Refrigate` block so the scheme regenerates deterministically — every run target (run, test, profile, analyze, archive) declared with the configs we use.

**Alternatives considered**:
- *Drop the audio transceiver* in `WebRTCPlayer.makePeerConnection` to skip the prompt — but `RTCPeerConnectionFactory` still configures `AVAudioSession.playAndRecord` at init, so the crash would still happen on the first stream open. Even if it didn't, `setMuted(_:)` and Phase 4's two-way audio plan rely on audio transceivers existing.
- *Edit `Refrigate/Info.plist` directly* — works once, but xcodegen overwrites it from `info.properties` on the next regen.
- *Change the Makefile to `-scheme RefrigateTests`* — works (the test target depends on the app), but the broken scheme would still hurt anyone running `xcodebuild build -scheme Refrigate` or opening Xcode.

**Rationale**: Both keys are required for the documented setup (LAN Frigate + WebRTC live view); declaring both pre-emptively avoids burning a TestFlight round-trip on a second privacy-key crash. Declaring the schemes block is the only way to make `make test` reproducible regardless of xcodegen version drift; the implicit-scheme behavior turns out to have been version-dependent. Strings deliberately reference "Refrigate" rather than "this app" so App Store review (when it happens) has clear context for the mic permission.

## [2026-06-05] Credential edits verify before save and refresh captured clients

**Context**: The Phase 2 UX defer-it for updating Frigate credentials from Settings removes the previous sign-out/sign-in workaround. The saved credentials live in Keychain, while connected tabs hold already-created `FrigateHTTPClient`, `ReloginInterceptor`, and `@State` view models that do not automatically observe keychain mutations.

**Decision**: Settings presents a dedicated Update Credentials sheet only for basic/jwt profiles. It preloads the saved username but requires the user to enter a password, verifies basic credentials with `/api/config`, verifies Frigate-login credentials with `/api/login`, and saves to Keychain only after verification succeeds. On save, `RootView` increments `credentialRevision` and applies that revision as `.id(...)` to the Cameras/Grid/Events tabs so their captured clients and state-backed view models rebuild with fresh auth.

**Rationale**: Verification-before-save prevents replacing a working keychain entry with bad credentials. The revision refresh avoids a subtle stale-auth state where the keychain is updated but already-mounted tab view models continue using clients built from the old credential.

## [2026-06-05] Camera Detail live view has no HLS fallback

**Context**: A physical-device product test showed Camera Detail falling back from WebRTC to `HLSPlayer` and presenting a raw AVPlayer error: `HLS: The requested URL was not found on this server. [CoreMediaErrorDomain -12938]`. The app built that player from `/api/<camera>/master.m3u8`, but current Frigate live view uses WebRTC/MSE/jsmpeg; HLS playlists are documented for VOD/recording playback, not per-camera live view.

**Decision**: Camera Detail is WebRTC-only for live video, with the existing polled snapshot behind the video surface as the fallback visual. `StreamCoordinator` supports an optional fallback player for future recording/VOD use, but Camera Detail passes no fallback and no longer exposes a WebRTC/HLS toggle.

**Rationale**: Falling back to a known-invalid live HLS endpoint masks the real WebRTC problem and produces a worse product experience than a current snapshot. The next physical-device test should verify WebRTC itself rather than chase AVPlayer/HLS errors.

## [2026-06-05] Camera thumbnails bypass URL caches

**Context**: A physical-device product test showed live view working but Cameras/Grid thumbnails staying frozen. Both surfaces use `RefThumbnail`, which was already polling, and `ThumbnailService.refresh` was already issuing a new request. The requests all used the same `/api/<camera>/latest.jpg` URL with default URLSession cache behavior, which lets URLSession, reverse proxies, or Frigate response headers reuse the first JPEG.

**Decision**: Thumbnail network fetches use `.reloadIgnoringLocalCacheData`, `Cache-Control: no-cache`, and `Pragma: no-cache`. Forced refreshes append a monotonic `_refrigate_thumb=<n>` query param.

**Rationale**: `/latest.jpg` is a moving resource but its URL is stable. The app-level in-memory freshness cache is the only cache we want for this path; HTTP-level caches make polling appear broken.

## [2026-06-05] Liquid Glass adoption stays centralized in design-system wrappers

**Context**: The app targets iOS 18+ but should adopt iOS 26 Liquid Glass where available. The same visual surfaces recur across the app: cards, chips, grouped chips, media overlays, and action buttons.

**Decision**: Add `RefGlass.swift` as the only place that directly calls iOS 26 Liquid Glass APIs for this pass. It exposes availability-gated wrappers for `glassEffect`, `GlassEffectContainer`, `.glass`, and `.glassProminent`, with fallbacks matching the previous iOS 18 surfaces.

**Rationale**: Centralizing the availability checks prevents scattered one-off glass styling and keeps pre-iOS 26 behavior explicit. Feature views opt into project-owned design-system modifiers instead of depending directly on platform API shape.

## [2026-06-05] Thumbnail update badges reflect successful fetch time

**Context**: Cameras and Grid now show a HomeKit-like last-updated affordance for camera thumbnails. The app polls thumbnails on an interval, but a poll can fail or return a cached service value.

**Decision**: The badge timestamp is sourced from `ThumbnailService`'s cached `fetchedAt` / successful network refresh time through `ThumbnailSnapshot`, not from view appearance, timer ticks, or requested poll time.

**Rationale**: Users are trying to answer "how stale is the visible JPEG?" A request timestamp would claim freshness even when the fetch failed, and a render timestamp would make cached images look newer than they are.

## [2026-06-05] Cameras and Grid are one camera browser

**Context**: The separate Cameras and Grid tabs both loaded the same cameras and navigated to the same Camera Detail screen. During physical-device testing, the user said separate camera/grid navigation was not useful and asked for a view toggle instead.

**Decision**: Remove the standalone Grid tab and make Cameras a single `NavigationStack` with a persisted layout picker: list, compact grid, and large one-column grid. The compact grid keeps the old Grid density, and the large grid is always one full-width camera tile per row.

**Rationale**: View density is a display preference, not a separate navigation destination. Keeping it inside Cameras avoids duplicate tabs and keeps future camera browsing affordances in one place.

## [2026-06-06] Timeline review starts as Camera Detail stitched previews

**Context**: The user identified Scrypted/Unifi-style stitched motion review as one of the most important workflows: they usually inspect animated motion previews, not full recordings. The app currently has Camera Detail live view and Event Detail snapshot/clip playback, but no timeline.

**Decision**: The first timeline slice will live inside Camera Detail. Camera Detail gets remembered Live/Timeline modes, defaulting to Timeline. Timeline mode shows today's events + motion for that camera and plays stitched old-to-new transition previews using Frigate preview endpoints. The preview loader adaptively probes MP4/GIF and remembers the working format. Large jumps are capped near the destination. Recording-aware lane, top-level timeline, and Event Detail animated hero are follow-ups.

**Rationale**: This ships the user's fastest daily review loop first without requiring full recording playback or a new top-level navigation surface. Keeping it in Camera Detail preserves per-camera context, exercises the preview-loading boundary needed by later timeline/event-preview work, and avoids overbuilding the full NVR timeline before the stitched-preview behavior is proven against the user's real Frigate server.

## [2026-06-10] Audio session launch setup configures routing but does not activate

**Context**: WebRTC live view touches iOS audio routing even when Refrigate is receive-only. The app already declares microphone usage because WebRTC initializes `AVAudioSession.playAndRecord`; the remaining product need is predictable live-audio routing through the speaker and Bluetooth headset path.

**Decision**: At app launch, configure `AVAudioSession` to category `.playAndRecord`, mode `.videoChat`, and options `.defaultToSpeaker` + `.allowBluetoothHFP`. Do not call `setActive` during launch. Log configuration failures and keep launching.

**Rationale**: The category and mode need to be in place before the first WebRTC player negotiates audio, but activating the session at launch can grab audio focus and alter system routing before the user opens a live camera. Activation stays with the playback stack that actually needs audio.

## [2026-06-13] Phase 1 live-view reliability hardening (WebRTC)

**Context**: The v1 readiness review scored live-view reliability 2/5 and the
codebase confirmed: `.playing` was yielded on track-attach (not first frame, so a
track that attaches but never decodes read as healthy over a frozen view); the
ICE-state delegate was an empty stub (a post-first-frame death was never
detected); the negotiation-deadline timer was dead code without an HLS alternate
(a hung handshake spun forever); the audio session was configured at launch but
`setActive` was never called (remote audio wouldn't route); there was no
scenePhase teardown and no auto-reconnect. Grounded against the actual
`WebRTC.xcframework` headers via a research workflow (`wf_1af592fe-e8a`).

**Decision**:
- **First-frame gating** — yield `.playing` from `RTCVideoViewDelegate.videoView(_:didChangeVideoSize:)` (the renderer adapter calls `setSize` only on the first decoded frame + resolution changes) with a one-shot latch reset per connection. Track-attach no longer yields `.playing`.
- **Connection-state detection** — observe the unified `RTCPeerConnectionState` (catches DTLS death the legacy ICE-only state misses): `.failed`/`.closed` → fail; `.disconnected` → 5s grace, then re-read the live `connectionState` and fail only if still down (WebRTC often self-heals); `.connected` → recovery.
- **Audio → `RTCAudioSession`, SUPERSEDING the [2026-06-10] direct-`AVAudioSession` decision.** Mutating `AVAudioSession.sharedInstance()` directly desyncs WebRTC's internal activation refcount — itself a no-audio cause (`RTCAudioSession.h` forbids it). Category config + activate/deactivate now go through `RTCAudioSession` under `lockForConfiguration`, off the main actor. Activate once on first unmute, deactivate once on teardown.
- **Coordinator-driven bounded reconnect** — the `StreamCoordinator` arms the deadline even with no alternate; on failure it swaps to an alternate if present, else bounded-reconnects the same player (exponential backoff, default 3 attempts) surfacing `.connecting`, yielding `.failed` only after exhaustion. A `generation` token dedups the deadline-vs-player-`.failed` double-fire; the cached mute intent is re-applied on every `.playing`.
- **Player recreates its state channel per `start()`** and `start()` is idempotent (teardown-first); scenePhase tears down on background and restarts only on a real background round-trip.
- Off-LAN live stays out of scope (LAN-only v1): STUN-only, no TURN; reconnect on `.failed` is safe because off-LAN isn't a supported live path.

**Adversarial verification caught a blocker** (`wf_d7f1e775-4ea`): the first cut had the player reuse one unbounded `AsyncStream` across reconnects, so a stale buffered `.failed`/`.idle` replayed into the reconnected bridge and killed every reconnect — invisible to the simulator (which never reaches a real `.playing`/ICE failure). The fresh-channel-per-start + generation-guard + idempotent-start fixes resolve it; the coordinator state machine is unit-tested, the player behavior is compile-verified and pending on-device smoke.

**Rationale**: The simulator can't decode the stream or exercise ICE, so this path has no automated regression net — correctness was bought with header-grounded research up front and adversarial review of the diff after, rather than runtime testing. Every reliability fix here remains device-manual-verify.

## [2026-06-13] Phase 2 events: management + ergonomics; default-to-Live deferred

**Context**: v1 Phase 2 — finish the events/review half. The v1 gap matrix listed
"default camera detail to Live" as a should, but that **directly contradicts the
[2026-06-06] decision** where the owner explicitly preferred Timeline-first
(stitched motion previews are their fast daily review loop).

**Decisions**:
- **Delete false positive** — `DELETE /api/events/{id}` via a new
  `FrigateHTTPClient.delete` + `FrigateClient.deleteEvent`; `EventSyncService.delete(id:)`
  removes the cached row (fetch-all + in-memory filter, same non-Sendable `@Model`
  strict-concurrency reason as `prune`). Server delete first, then local, and the
  selection clears only on success (a failed delete keeps the row + surfaces an alert).
  Lives as a destructive button in the detail body, not the toolbar (`.topBarTrailing`
  is eaten by the iPad sidebar TabView, same as the share affordance).
- **Fullscreen** — the event clip uses `AVPlayerViewController` (via `ClipPlayerView`)
  for a native fullscreen button + scrubber, which SwiftUI `VideoPlayer` lacks. PiP is
  left OFF (it needs the `audio` `UIBackgroundMode`, which a security-camera app
  shouldn't declare just for clip PiP — deferred).
  The live view uses a `fullScreenCover` hosting the SAME player `UIView`; because that
  view is a single instance, the inline `VideoSurface` is REMOVED (not hidden) while
  fullscreen is up so it can't be double-parented. `ZoomableContainer` adds pinch-zoom +
  pan. Landscape works via device rotation (no orientation lock declared).
- **Durable clip share** — the re-muxed plain MP4 now lands in a durable
  `caches/shared-clips` dir (outside `tempFiles`, so `stop()`/`onDisappear` doesn't
  delete it under an in-flight share), swept on the next clip open to stay bounded;
  `EventDetailScreen` shares that file URL.
- **Live-updating feed** — a 15s foreground poll `.task` in `ConnectedEvents` (the
  accepted v1 default; MQTT/WS consumer remains post-v1). The OS suspends the task while
  backgrounded.
- **DEFERRED: default-to-Live** — kept `CameraDetailMode.defaultMode = .timeline` rather
  than reverse the owner's explicit [2026-06-06] preference. Flagged for the owner to
  decide; not changed unilaterally.

**Rationale**: Most of Phase 2 is simulator-runnable (unlike Phase 1's WebRTC), so the
client/store changes are unit-tested and the UI is build-verified; the one genuinely
tricky piece (single-UIView fullscreen re-parenting) plus the file lifecycle got an
adversarial diff review.

## [2026-06-13] Phase 3 (part 1) notifier delivery reliability

**Context**: v1 Phase 3 — notification reliability. The notifier could silently DROP
alerts: `mqtt.Connect` used a randomized client id + default `CleanSession=true`, so any
alert published while the notifier was reconnecting/restarting was lost (the worst failure
for a security notifier). Plus the alert path was latency-prone (a blocking Frigate
snapshot fetch on the MQTT callback + a sequential device fan-out) and a busy camera could
bury the lock screen.

**Decisions (delivery-reliability slice — Go notifier)**:
- **At-least-once MQTT** (the accepted v1 default) — a STABLE client id (`MQTT_CLIENT_ID`,
  default `refrigate-notifier`) + `CleanSession(false)` + `ResumeSubs(true)` + a bounded
  `MaxReconnectInterval(30s)`, with the existing QoS1 subscribe. The broker now retains the
  subscription and queues matching messages while the notifier is offline, redelivering on
  reconnect. Unit-tested via an extracted `buildOptions` (asserts CleanSession=false +
  stable id + bounded reconnect). *True end-to-end reconnect-redelivery needs a real broker
  — part of the deferred infra smoke; the settings are the fix.*
- **Alert latency** — the Frigate snapshot fetch is bounded by a 5s context timeout (a slow
  Frigate degrades to a text-only push instead of stalling the banner), and the per-device
  fan-out is concurrent (`sync.WaitGroup`; mock made race-safe, suite passes `-race`).
- **Grouping** — `thread-id = camera` in the aps payload stacks a camera's alerts into one
  lock-screen group; `apns-collapse-id = review id` + a 1h `apns-expiration` (new
  `apns.SendOptions` threaded through `Pusher.Send`) so a re-sent alert collapses and a
  stale one doesn't resurface. The NSE's `mutableCopy()` preserves the system-set
  `threadIdentifier`, so no NSE change was needed.

**Remaining Phase 3** (separate slice): empty-detection alerts should deep-link to the
camera (iOS routing); persist snapshots to SQLite so a delayed-open/after-restart push
keeps its thumbnail; PushManager + APNs-routing + MQTT-glue tests.

**Rationale**: The notifier is pure Go with fast tests, so this slice is genuinely
unit-tested (+ `-race`, `go vet`) rather than relying on device verification — a real
contrast to the WebRTC phases.

## [2026-06-13] Phase 3 (part 2) snapshot durability + empty-detection deep-link

**Decisions**:
- **Persist snapshots to SQLite** (the accepted v1 default) — the snapshot cache was
  in-memory (10-min TTL), so any notifier restart (add-on update / reboot) or a push opened
  >10 min later degraded to text-only. Moved persistence into the SQLite `store` (a
  `snapshots` table capped to 256 most-recent rows); `snapshot.Cache` now wraps a `Repo`
  interface (the store implements it), keeping the per-entry nonce + constant-time compare +
  TTL access control in the snapshot package. TTL raised to 24h so an overnight / late open
  still resolves its thumbnail. Store + cache both unit-tested (incl. a survives-a-reopen
  test that proves persistence).
- **Empty-detection alert → camera deep-link** (the accepted v1 default) — a motion-only /
  pre-detection alert carries a camera but no `eventId`, and the router previously *ignored*
  it (tap to nothing). `NotificationRouter` now records `pendingCamera` when there's no
  event id; `RootView` routes to the Cameras tab and pushes Camera Detail by name (Camera is
  keyed by name, so a name-only value reaches the same destination — live + timeline work,
  metadata is just sparse until config loads). Router unit-tested.
- **APNs Send routing** — extracted `Client.clientFor(env)` (the sandbox/production gateway
  selection the review flagged as untested) and unit-tested it.

**Remaining Phase 3 tail** (small, lower-value): PushManager unit tests (needs a
protocol-seam refactor — it's coupled to UNUserNotificationCenter/UIApplication singletons +
fire-and-forget Tasks; the registration *client* is already tested); a trivial MQTT-glue
test; and the real-broker reconnect-redelivery smoke (needs a live broker — part of the
deferred infra verification).

## [2026-06-14] Phase 4 release-independent cleanup (UX + version + CI)

**Decisions**:
- **Sign-out clears the Frigate session cookie** (privacy fix the review flagged MUST) —
  `signOut()` now deletes every `HTTPCookieStorage.shared` cookie matching the server host
  (host-scoped + scheme-agnostic via a tested `cookie(_:matchesHost:)` helper, rather than the
  scheme/path-filtered `cookies(for:)`), so the `frigate_token` JWT can't persist for the next
  profile and get re-attached by the players. Push deregister stays best-effort in a Task; the
  in-flight players are torn down by the view unmount on `profileStore.clear()`.
- **Version single-source** — `info.properties` for BOTH the app and the
  NotificationService extension reference `$(MARKETING_VERSION)`/`$(CURRENT_PROJECT_VERSION)`;
  bumped to 0.3.0. Previously the generated Info.plists hardcoded 1.0/1 (which won over the
  build setting). **Adversarial review caught the extension still hardcoding 1.0** after the app
  bump — an app/extension version mismatch that App Store / TestFlight upload validation rejects;
  fixed so they stay in lockstep.
- **Global tint** — `.tint(Color.refAccent)` at the WindowGroup so system controls match the
  design system.
- **CI** — GitHub Actions (`.github/workflows/ci.yml`): a Linux notifier job (`go vet` +
  `go test -race`, setup-go via `go-version-file`) and a macOS iOS job (`macos-15`, xcodegen,
  stubbed `Local.xcconfig`, `xcodebuild test` on a generic iPhone simulator, signing disabled).
  Verified against current actions/runner-images (macos-15 Xcode + iPhone 16 simulator + Go
  release) that it will actually pass — destination pinned `OS=latest` for determinism. The
  Makefile `DEST` is now overridable.

**Deferred (with rationale)**: Cameras → NavigationSplitView. The camera browser's
list/compact-grid/large-grid layouts don't fit a narrow sidebar, so the Events-style two-column
layout isn't a clean match; the NavigationStack (full-width grid → push to detail) is the right
fit for grid content. The iPad inconsistency with Events is justified by the different content.

**Rationale**: All Phase-4 work is build/test-verifiable (no device dependency) and was put
through an adversarial diff review whose CI-environment lens researched the live GitHub runner
images — which is how the extension-version App-Store blocker (invisible to simulator builds)
was caught before an upload would have failed.

## [2026-06-14] Phase 5 App-Store ceremony (privacy manifest, export compliance, keychain)

- **Keychain `.whenUnlockedThisDeviceOnly`** on BOTH stores (`KeychainStore` credentials +
  `NotifierSettings` registration secret) — keeps secrets out of iCloud Keychain + encrypted
  backups so they never migrate off-device. **Chose `WhenUnlocked` over `AfterFirstUnlock`**:
  verified the NotificationService extension never reads the Keychain (only the App Group
  defaults; snapshots are nonce-gated), so no locked-device background reader exists to fail on
  the stricter lock-state. If the NSE ever needs credentials, this MUST move to
  `.afterFirstUnlockThisDeviceOnly` (locked-device pushes are the common case).
- **`PrivacyInfo.xcprivacy`** — `NSPrivacyTracking=false`, empty tracking-domains + collected-data
  (no backend/analytics/3p SDKs → nothing "collected" in Apple's sense). Required-reason APIs
  declared by **auditing actual call sites**, not boilerplate: UserDefaults `CA92.1`
  (profiles/notifier settings, app-local) + file-timestamp `C617.1` (clip-cache age-out reads
  `.contentModificationDateKey`). `.size` is a file attribute, NOT the disk-space category — left
  undeclared. NSE uses none of these APIs, so the manifest is app-target-only.
- **`ITSAppUsesNonExemptEncryption=false`** in `project.yml` info.properties (standard TLS only =
  exempt) so every TestFlight/App-Store upload skips the export-compliance prompt.
- **Archive succeeded, signed Apple Development** (dev cert in keychain); `-exportArchive` for
  app-store-connect failed **"No Accounts"** — no Apple ID in the CLI/Xcode account session to
  mint the distribution cert + App Store profile. **Decision: upload via Xcode Organizer GUI**
  (owner's call) rather than wiring an ASC API key. Archive at `build/Refrigate.xcarchive`,
  version 0.3.0 (1), validated: encryption key + bundled manifest + embedded NSE all present.

**Upload validation round 2** — first Organizer upload FAILED validation with two errors (the
archive-time iPad-orientation warning was in fact a HARD upload blocker, not advisory):
1. **Missing `UISupportedInterfaceOrientations`** — iPad multitasking requires all four declared.
   Fix: iPhone = portrait + both landscapes (preserves the prior absent-key default so fullscreen
   video still rotates, no lock); `~ipad` = all four. Declared in `project.yml` app info.properties.
2. **`.appex` missing `CFBundleDisplayName`** — app-extension bundles require it. Added
   `CFBundleDisplayName: Refrigate` to the NSE info.properties.
Re-archived clean (no orientation warning); both verified in the bundle.

**Benign upload warning (every upload)**: "Upload Symbols Failed — archive did not include a dSYM
for WebRTC.framework". The prebuilt `stasel/WebRTC` SPM binary ships no dSYM; only app + NSE dSYMs
upload. Upload still SUCCEEDS. Accepted permanently — project constraint is "no crash reporting,"
so WebRTC-internal symbolication has no value. Do NOT treat as a blocker.

**Gate**: this build is TestFlight-beta-only — NOT for public App-Store review until Phase 6
(recordings timeline) + on-device verification close.

## [2026-06-14] UI/UX/IA redesign — Unified Timeline (Direction B, approved)

- **Reframe**: owner's "UI/UX/AI" ask was **IA = information architecture**, not artificial
  intelligence. AI-features track explicitly dropped. Scope = UI craft + UX flows + reimagined IA.
- **Primary job**: review-first ("see what just happened" across all cameras); entry mix is
  balanced cold-open vs. notification-tap.
- **Chosen IA = Direction B "Unified Timeline"** (owner picked the most ambitious of 3 over the
  recommended A): one time axis fuses *detections* + *continuous footage*; tapping any moment opens
  that camera then (live if now, recorded scrub if past). Tabs: **Timeline** (default) / **Cameras**
  / **Settings**.
- **Four screens designed + approved** (rendered HTML mock-ups, harness-deck run `timeline-ia-b`):
  Timeline Home, Scrubber, Event Detail, Camera Gallery. Locked defaults (overridable by the design
  pass): vertical feed + left footage rail, Cameras stays a tab, rich cards, pinned live-glance strip.
- **Visual language**: dark-first NVR on existing `Ref*` tokens; accent `#5BA8FF`; label-colour
  system person=blue / car=purple `#C792EA` / animal=green `#46DD86`; live=green `#46DD86`,
  rec=amber `#F6C76B`; Liquid Glass header/tab-bar/scrubber.
- **LANDMINE — Phase-6 dependency**: the *footage/scrub* layer (recorded playback, has-footage
  shading) needs the unbuilt `/vod` recordings work. Mock-ups define the full target AND require a
  graceful **events-only degraded state** until Phase 6 ships.
- **Handoff**: external "claude design" pass owns producing the high-fidelity designs. Prompt +
  rendered mock-up report committed at `.harness/timeline-ia-b/` (`claude-design-prompt.md`,
  `report.json`). NOT yet built in SwiftUI — design-only stage.

## [2026-06-15] Signal redesign — SwiftUI implementation (Direction "Signal × Track")

claude design returned the **"Signal × Track"** fusion (dense list + Track's thick bottom
filmstrip + squared camera grid); bundle `Refrigate Signal.dc.html` + `HANDOFF.md`. Implemented as
a self-contained, mock-driven, preview-first module under `ios/Refrigate/Features/Timeline/`.

- **Scope cut**: built **iPhone + iPad** in the existing iOS target; **macOS deferred** (separate
  target — WebRTC/push/signing). Components kept platform-agnostic so macOS can follow.
- **Design-only / mock-driven**: every component + screen has `#Preview`s (dark+light) on
  `MockTimelineData` (the design's exact mock). Live wiring maps real `FrigateEvent`/`Camera` via
  `TimelineViewModel`; **real clip playback / delete in the new screens is a follow-on** (the old
  Events tab retains the working clip flow — kept alongside, non-destructive).
- **Tokens on `extension ShapeStyle where Self == Color`** (not `Color` statics) — makes BOTH the
  `.foregroundStyle(.signalFg)` shorthand AND explicit `Color.signalFg` resolve with NO ambiguity.
  3 of 4 component agents independently hit the shorthand-vs-ShapeStyle wall; this is the fix.
- **`server.hasRecordings` gates the footage layer**; **defaults to `.degraded`** (Phase 6 unbuilt)
  so the events-only path is the live default: amber "Recordings unavailable" banner, the bottom
  scrubber collapses to a dashed track driven by **real event-positioned ticks**
  (`TimelineViewModel.degradedScrubber(from:)`), the player becomes an event-clip player with
  Jump-to-Live still enabled.
- **IA wiring**: Timeline is the new **default tab** in `RootView`; existing app already uses
  `.tabViewStyle(.sidebarAdaptable)` (iPad sidebar for free). Compact = list + bottom scrubber;
  regular = `SignalLargeLayout` three-pane (viewer + thick timeline + transport · right events list
  with filter chips).
- **Built via orchestration**: a Workflow fan-out built the 4 component files in parallel (frozen
  interfaces); I built foundation + screens + wiring inline. A 2nd Workflow ran a 4-lens adversarial
  review (fidelity / concurrency / SwiftUI / states) → 13 findings, all applied (chiefly **≥44pt hit
  targets** via 44pt frame + `contentShape` keeping the small visible chrome, and wiring the degraded
  ticks to real data — `degradedScrubber(from:)` was dead code).
- **Verification**: builds green under Swift 5.10 / strict-concurrency=complete /
  warnings-as-errors; full iOS suite passes (no regression). Visual fidelity is **preview-verified,
  NOT yet device/simulator-rendered** — a human visual pass on real screens is the open check.

**Follow-ons** (roadmap Now): live clip playback/delete in the new Event Detail + Scrubber; retire
the old Events tab once parity; real footage thumbnails (currently dark-gradient stand-ins);
camera-list in the iPad sidebar; macOS target; full scrubber wiring when Phase 6 `/vod` lands;
Dynamic Type (fonts are fixed-size to match the pixel spec).

## [2026-06-15] Signal redesign — feature round (filter, snapshots, clip, delete, poll)

Ultracode autonomous feature build on the redesign. Workflow fan-out built 4 components in parallel
(`TimelineFilterSheet`, `SignalSnapshot`, `SignalSkeleton`, `SignalClipPlayerView`); I wired them in;
2nd workflow ran a 3-lens adversarial review (7 findings, all applied).

- **Filter**: `TimelineFilter` (detection class + camera set) + dark `TimelineFilterSheet`; wired the
  previously-dead iPhone filter button (active-count badge, empty-result copy, gap-drop when active).
  Headless `TimelineFilterTests`. iPad keeps its own inline chips (not unified — follow-on).
- **Real imagery**: `SignalSnapshot` (ThumbnailService `imageAtURL`, dark-gradient fallback) wired
  into `SignalEventRow`/`RowWide` + Event Detail media. Cancellation-guarded post-await write.
- **Clip playback**: `SignalClipPlayerView` reuses the existing `ClipPlayer` (download + passthrough
  remux of Frigate's fragmented MP4); launched via `fullScreenCover` from the detail play button
  (gated on `hasClip` + non-nil clipURL).
- **Delete**: confirm dialog → `interceptor.deleteEvent` → drop locally + pop; **failure surfaces an
  alert** (review caught the silent-failure path).
- **Live data**: `TimelineViewModel` gains `client` + `thumbnails`, snapshot/clip URL builders,
  `delete`, and `load(showLoading:)` with an `@ObservationIgnored` in-flight guard (coalesces the
  20s foreground poll vs. pull-to-refresh vs. initial load). Container adds the poll + a skeleton on
  first load. `RootView` threads `client` + `thumbnails`.
- **DEBUG gallery harness** (`SignalGalleryHost`, `-uiScreen <name>`) made **permanent** (DEBUG-only,
  never Release) so every redesign screen is sim-screenshottable without a server — supports the
  standing "always sim-verify before delivery" preference.
- **Verification**: builds green (strict concurrency + warnings-as-errors); suite passes; filter
  sheet + skeleton + timeline **sim-verified** (iPhone). Snapshot/clip/delete are wired but need a
  live server to render real images — offline shows the gradient fallback.

**Still open**: wire `SignalCamerasScreen` into the Cameras tab (currently old design; removed the
dead `cameraSnapshotURL` until then); unify iPad filter chips with `TimelineFilter`; the prior
follow-on list above.

## [2026-06-15] Redesign complete (3-tab IA) + cleanup + CachedEvent coupling

All 3 tabs redesigned (Timeline/Cameras/Settings); old Events tab retired; orphaned pre-redesign
files removed in phases (old Cameras browser, old Settings, old Events-tab screens) — each with a
green build+test gate. Extracted shared `friendlyMessage` → `Frigate/FriendlyMessage.swift`.

- **KEPT (not orphaned, non-obvious):** `CachedEvent`/`EventStore`/`EventSyncService` (SwiftData) +
  the `modelContainer` — the live `CameraDetailScreen` embeds `CameraTimelineScreen`, which reads
  `@Query [CachedEvent]` for its **event markers**. Also `ClipPlayer` (reused by
  `SignalClipPlayerView`), `CameraBrowserLayout`/`CameraOrder` (unit-tested), `CameraDetailScreen`.
- **LANDMINE fixed:** retiring the Events tab removed the **only `CachedEvent` writer**, so the
  camera-detail timeline markers went empty. Fix: `TimelineViewModel.load()` now `ingest`s fetched
  events into SwiftData (+ `prune`), and `delete()` removes from the cache — restoring the markers.
  The Timeline is now the single event fetcher + cache writer. (Footage previews/scrub were never
  affected — they fetch via the client.)
- **Remaining orphans (minor cleanup):** `ClipPlayerView` in `Streaming/VideoControls.swift` (only
  the deleted old detail used it; `ZoomableContainer` in the same file is still used by
  `CameraDetailScreen`); `EventSyncService` is now app-write-only via the Timeline + test-covered.

## [2026-06-15] Phase 6 — continuous-recordings timeline (/vod HLS)

Implemented the footage scrubber against Frigate's recordings API (researched from media.py v0.14.1).
- **Endpoints**: `/api/<camera>/recordings?after&before` (epoch-second segments) for footage +
  detection; `/vod/<camera>/start/<unix>/end/<unix>/index.m3u8` (nginx-vod-module HLS) for
  scrubbable recorded playback; `/api/.../clip.mp4` for range export. Unix-second start/end form
  (no timezone path math).
- **HLS auth**: AVPlayer's HLS loader does NOT read `HTTPCookieStorage`, so `RecordedPlayer` injects
  the `frigate_token` cookie via `AVURLAssetHTTPHeaderFieldsKey` (same pattern as `HLSPlayer`). HLS
  seeks natively — no download/re-mux (unlike the event `ClipPlayer`). Cookie is captured at load;
  no mid-playback JWT refresh (acceptable; documented).
- **Segment→cells**: Frigate emits ~10s segments (8640/day); `FootageScrubberBuilder.mergeSpans`
  collapses them (60s gap threshold) into a handful of footage spans + real gaps → scrubber cells
  (weight = seconds). Unit-tested.
- **Capability detection (key decision)**: `TimelineViewModel` probes up to 3 enabled cameras for
  today's recordings. Distinguishes definitively-empty (`[]`, latch degraded) from probe failure
  (`nil`, retry next poll) so one transient blip can't strand a recording server in "Recordings
  unavailable". Cached across the 20s polls.
- **LANDMINE / limitation**: the cross-camera bottom-bar scrubber + the global `hasRecordings` flip
  derive from ONE representative camera's footage (the per-camera Scrubber screen is accurate). A
  true cross-camera footage union is a post-v1 refinement.
- **Seek tuning**: 0.5s seek tolerance for the continuous drag (zero-tolerance per drag-frame = janky
  HLS scrub + seek pileup). Auto-start only on the first `.readyToPlay` (HLS re-enters it after
  seeks). "Latest" = recorded tail at load, not true-live (labeled accordingly).
- **Verification**: data layer unit-tested; builds green; **recorded playback/scrub is on-device-only
  (sim can't decode camera footage)** — owner verification is the final gate. This was the last
  REQUIRED v1 phase (with Phase 5) → v1 feature-complete pending on-device sign-off. macOS deferred.

## [2026-06-16] CLI TestFlight upload via account-level ASC API key

**Context**: Refrigate's TestFlight upload was believed to require the Xcode Organizer GUI — bare `xcodebuild -exportArchive` failed "Failed to Use Accounts" (no Apple ID in the CLI session), so the roadmap treated the GUI as the only working path.

**Decision**: Upload from the CLI by passing the App Store Connect **auth-key** flags (`-authenticationKeyPath/-authenticationKeyID/-authenticationKeyIssuerID`) with the **account-level** ASC API key shared across the user's apps (`~/.appstoreconnect/AuthKey_J79935N6P6.p8`, issuer `fe27785a-1413-46ff-bd82-111de0da024f`), plus an `ExportOptions.plist` (`method=app-store-connect`, `destination=upload`, `teamID=K7CBQW6MPG`, automatic signing). Captured as `scripts/ios-testflight.sh` (mirrors tesela/hermes-voice).

**Rationale**: The "no accounts" error was never about the account — it was the missing auth-key flags. The same account-level key already drives tesela/simmersmith/hermes-voice releases; refrigate is on the same team (K7CBQW6MPG), so it just works. The dev-signed archive is re-signed for distribution during export via `-allowProvisioningUpdates`. The WebRTC-dSYM upload-symbols warning is benign (no dSYM for the prebuilt xcframework) — ignore it.

## [2026-06-16] iPad fixes + multi-model bug hunt + honest iPad viewer

**Context**: Owner on-device iPad feedback (thin camera tiles, dead bottom scrubber) + a 5-model adversarial bug hunt on the redesign/Phase-6 code while they tested.

**Decisions**:
- **Camera tiles**: 16:9 aspect ratio (not fixed height) + size-class-adaptive grid (2-up iPhone, adaptive iPad). A fixed 86pt height turned wide iPad tiles into strips.
- **TimeScrubber has ONE gesture**: a single `onSeek:(fraction, isFinal)` that fires continuously. The recorded scrubber drives live seek via it; the timeline-home opens the player only on `isFinal`. Earlier (today) the home's internal gesture SHADOWED the recorded screen's external `.gesture` (child gesture wins) → recorded drag was dead. Callers must NOT wrap TimeScrubber with their own gesture. (Found by minimax-m3.)
- **Recordings probe re-runs**: the `recordingsChecked` gate was one-shot → footage strip froze all session and blanked after midnight. Now re-probes on user refresh (`forceProbe`), day rollover, and a 120s throttle; the window end is the probe instant (so probe `before:` == window edge — no phantom right-edge gap).
- **iPad Timeline viewer Phase 1**: replaced the non-functional placeholder (fake gradient/play-icon, decorative transport, hardcoded "1:52 PM") with a real focused-camera snapshot glance + "LIVE" pill + "Open <camera> live" → the proven `CameraDetailScreen` (via a `$liveCamera` nav destination). Chose reuse-via-navigation over embedding WebRTC in-place to avoid live-stream lifecycle risk I can't sim-verify; live/recorded in-place is the deferred Phase 2.

**Tooling lesson — Agent `isolation: "worktree"` branched from a STALE base** (a pre-redesign commit, 2 ancestors back), so the sonnet sidebar agent faithfully built against the OLD deleted Cameras code (`CamerasViewModel`/`ConnectedCameras`) and produced unmergeable work — it honestly flagged the type mismatch, which was the tell. Discarded it; re-ran NON-isolated in the main tree (sees current code). Prefer non-isolated agents on disjoint files over worktree isolation here.

**Model scorecard**: head-to-head results appended to `~/.claude/model-scorecard.md` — minimax-m3 found the highest-impact bug, kimi-k2.7-code (via `-p @file`) crushed native haiku on the layout lens, qwen3.7-max solid; native sonnet precise but mis-calibrated severity. Pi models matched/beat the native subagents this round.

## [2026-06-16] Timeline UX round 2 (owner feedback): zoom, strip filter, camera controls

**Context**: On-device iPhone feedback — bottom timeline spanned the whole day (events crushed to invisible ticks); the top camera strip did nothing on tap; camera reorder/size controls were lost in the redesign. Owner picked (AskUserQuestion): strip→filter, zoom = gestures+buttons (default 2h), camera = reorder+density.

**Decisions**:
- **Windowed scrubber**: the bottom scrubber renders a configurable VIEW WINDOW (default `@AppStorage timelineDefaultWindowSeconds`, 2h) over the day, not the whole day. `ZoomableScrubber` owns `viewStart/viewEnd`; pinch=zoom (around centre), drag=pan, tap=seek (→ recorded player at that wall-clock time), preset chips (1h/2h/6h/Day) + "Now". Rendered from PRE-MERGED `FootageSegment`s via `FootageScrubberBuilder.windowed(...)` so re-rendering each gesture frame is cheap (no re-merge of thousands of raw segments). `TimelineViewModel` exposes `footageSpans`/`footageEvents`/`footageWindow`; `scrubDestination(at:)` replaced the fraction-based one.
- **TimeScrubber gesture is now conditional** (`SeekGesture` ViewModifier — attaches the seek DragGesture only when `onSeek != nil`) so `ZoomableScrubber` can wrap it with pan/pinch without the inner gesture shadowing the outer (the earlier shadowing-regression lesson, generalised).
- **A new-day re-clamp** (`onChange(of: dayRange)`) only resets the window if it fell outside the new range — footage-end advancing each poll does NOT disturb the user's zoom.
- **Live strip = camera filter**: tapping a strip tile toggles `TimelineFilter.cameras` (accent ring); recently-active cameras (event in last 15 min) sort first with an amber dot. Replaced the dead tap.
- **Camera reorder + density**: `@AppStorage` for grid columns (1/2/3, the ⌗ icon cycles) + a comma-joined camera-order string (⇅ → reorder sheet); the grid sorts by saved order, new cameras append. iPhone grid only (iPad uses the split-view sidebar) — applying order to the sidebar is a follow-up.

## [2026-06-17] Live camera view = big + pinch-zoomable, live-first (owner feedback)

**Context**: Owner's "most annoying part" — tapping a camera opened on the recorded Timeline tab with a small padded 16:9 live box (not zoomable), vs Apple Home's focused fill-the-screen, pinch-to-zoom live view.

**Decisions**:
- **Camera detail opens on Live** (`CameraDetailMode.defaultMode = .live`; `storageKey` bumped to `cameraDetailModeV2` so existing users get the new default rather than their stale persisted `.timeline`; the choice still persists after a manual switch). Tapping a camera means "show it live."
- **Live mode is now full-bleed + zoomable inline**: a `maxHeight`-filling ZStack with a width-filling 16:9 surface (centered, black bars — Apple-Home framing) wrapped in the existing `ZoomableContainer` (pinch / double-tap / pan, clamp 1–5×). The corner button still goes truly fullscreen (`LiveFullScreenView`) for landscape/edge-to-edge.
- **Metadata (Status) moved under the Timeline tab** so the live image isn't crowded (it was low-value during live viewing).
- The live image + zoom are **device-only** (WebRTC can't decode in the simulator; offline snapshots need the server) — layout reasoned + build/test-verified, owner verifies on-device.

## [2026-06-18] Camera detail → unified Apple-Home surface (live + recorded fused, bottom scrubber)

**Context**: Owner: "Put the timeline at the bottom like Apple Home rather than two tabs… default to live… click the live chip to switch back." Plus: restore the lost "updated Ns ago" thumbnail-age indicator. Design fork was posed via an hdeck report (`refrigate/20260618-camera-detail-layout`) with three rendered mockups; **owner chose option B — faithful Apple Home** (the bottom strip drives the MAIN surface into recorded footage).

**Decision**:
- **Tabs removed.** `CameraDetailScreen` is one surface, **live by default**, with an always-present bottom `ZoomableScrubber`. `CameraDetailMode` enum + `cameraDetailModeV2` storage key + its test deleted.
- **Scrub into the past → recorded HLS in the main surface.** Reuses `RecordedPlayer` (`/vod`) + `RecordedPlayerLayer` (extracted from `SignalRecordedScrubberScreen` into a shared `Features/Timeline/Components/RecordedPlayerLayer.swift`). A new `CameraScrubberViewModel` (`@MainActor @Observable`, calls `client.recordings`/`recordingVODURL` directly — no interceptor, mirroring `CameraTimelineViewModel`) owns per-camera footage + lazy player construction.
- **LIVE pill** returns to the live stream (stops the recorded player, restarts WebRTC). Entering recorded **stops the live stream first** to free the WebRTC decoder/peer connection. **Play/pause** button added on the recorded surface (resume after a background-pause without re-seeking).
- **`ZoomableScrubber` gained `playheadDate: Date?`** — when set (recorded mode) the playhead tracks playback instead of "now"; backward-compatible default `nil` (Timeline's all-cameras use unaffected).
- **"Updated Ns ago" badge restored**: the existing tested `ThumbnailUpdateBadge` (orphaned — wired into no view) now overlays the live surface, fed by `RefThumbnail(lastUpdatedAt:)` polling every 5s; the badge itself ticks every 1s.

**Scope cuts (v1, fast-follows)**: event ticks on the strip not wired (passing `events: []` — footage cells + playhead only); `MetadataSection` (Status) dropped from camera detail (no tab to host it, not in the Apple-Home model); recorded window fixed at load (`dayStart…loadTime`); recorded audio not gated by the live mute toggle. `CameraTimelineScreen` + its VM/preview tree are now **unreferenced dead code** (left in place — deleting the tree is a separate cleanup).

**Verify**: build green (iPhone 16 sim); full suite **134 green** (was 135 − the removed mode test). Live + recorded are **device-only** (WebRTC no-decode in sim; HLS recordings need the owner's Frigate server) — owner verifies on TestFlight.

## [2026-06-18] Cameras-grid thumbnails: faster refresh + restored "updated Ns ago" chip

**Context**: Owner on build 6: "thumbnails still take a long time to update and don't show the last time they were updated in the chip on the **cameras page**." The badge restored earlier landed on the camera *detail*, not the grid. The grid tiles render via `SignalSnapshot`, which used the one-shot uncached `imageAtURL` path (bare `UIImage`, **no timestamp**) and polled every **10s**; the initial frame used the bare `latest.jpg` URL, which URLCache can serve stale.

**Decision**:
- `SignalSnapshot` gained `lastUpdatedAt: Binding<Date?>?` (set on each successful fetch) and `maxHeight: Int?` (requests `latest.jpg?h=<n>` — a downscaled frame).
- **Live tiles now cache-bust the INITIAL load** (`bust:1`) so a stale URLCache `latest.jpg` can't linger until the first timed refresh; static event snapshots keep the bare cacheable URL (`bust:0`, `maxHeight` nil → byte-identical to before, no regression).
- **Refresh 10s → 5s** on the grid card, live-glance strip, and iPad sidebar tiles.
- **Downscaled frames** via `?h=` (cards 540, small tiles 240) — a 5s poll fetches a small image, not the full ~1920px frame: *faster* updates + far less bandwidth (resolves the adversarial-review medium finding on doubled full-res polling).
- `ThumbnailUpdateBadge` gained `interactive: Bool` — the grid uses the **non-interactive** compact chip (no nested Button inside the tappable tile); the detail surface keeps the tap-to-toggle-exact-time variant.

**Verify**: build green; **134 tests**. Adversarially verified via a 3-lens workflow (strict-concurrency / observation / regression+bugfix) → 0 correctness bugs (12 dismissed, incl. nested-button-tap + event-snapshot-regression confirmed safe), 1 medium (full-res polling → fixed with `?h=`), 1 nit (fetch-time vs capture-time timestamp — accepted). Real snapshots need the server → **device-verified**. Known minor (accepted): a non-live but online camera shows a one-shot chip that counts up (the frame genuinely is that old).

## [2026-06-19] Bug-bash remediation P1 — ConnectedSession composition root

**Context**: #1 architecture finding from the bug bash: `RootView.connectedView` built `FrigateHTTPClient`/`FrigateClient`/`ReloginInterceptor`/`ThumbnailService` inline in the view body on every render. Each container pins its *first* dep instance in `@State`, so tabs that first-init at different times captured *different* instances → no shared thumbnail cache, divergent interceptor state, per-render allocation churn, and a footgun every new surface inherits.

**Decision**: New `@MainActor final class ConnectedSession` (`App/ConnectedSession.swift`) holds the per-profile graph, built once in its init (absorbs the old `makeHTTPClient`/`makeInterceptor`). New private `ConnectedRoot` view owns it via `@State` and the `TabView`; `RootView` renders `ConnectedRoot(...).id("\(profile.id)-\(credentialRevision)")`. All three tabs now read `connected.client`/`.interceptor`/`.thumbnails` — the SAME instances. The top-level `.id` replaces the old per-container `.id(credentialRevision)`: a profile switch OR credential update recreates the whole graph (fresh auth) cleanly.

**Tradeoff (accepted)**: a credential update now also resets the Settings tab to its root (previously only Timeline/Cameras reset). The keychain save completes before the revision bump, so no data loss — just a fresh post-update UI, arguably more correct. Build + 124 tests green. View-identity/cache-sharing behavior is device-verifiable.

**P2 (done, commit 7a21761)**: deleted the orphaned ~1000-LOC camera-detail timeline-preview slice (offloaded to pi/gpt-5.5, reviewed). Follow-up: the SwiftData event-cache (`EventSyncService`/`CachedEvent`) lost its only `@Query` reader — decide whether to keep the write path.

## [2026-06-20] P5 reframed → removed the dead SwiftData event cache (not per-server scoping)

**Context**: P5 in the bug bash was "scope the event cache per server (cross-deployment privacy leak)." On inspection the premise no longer held: the cache's ONLY reader was the camera-detail timeline's `@Query`, **deleted in P2**. Post-P2, `EventSyncService` wrote `CachedEvent` on every poll and **nothing read it** — write-only dead code. No reader → the "leak" never surfaced (the app always displays live-fetched events).

**Decision** (owner picked "remove the dead layer"): deleted the entire SwiftData stack — `CachedEvent`, `EventStore`, `EventSyncService`, `EventSyncServiceTests`, and all `ModelContainer` wiring (RefrigateApp, RootView/ConnectedRoot, SignalTimelineContainer, TimelineViewModel). Eliminates the dead code, the per-poll SQLite writes, and the data-at-rest concern entirely. **No user-visible change** — events were already fetched live. A future camera-detail timeline that wants event caching should rebuild it with per-server scoping baked in. Build + **120 tests** green (was 124; −4 EventSyncServiceTests). Resolves the P2 "decide whether to keep the write path" follow-up.

**P3 (done)**: unified auth ingress for Camera Detail. `CameraScrubberViewModel` now routes its `recordings()` fetch through `interceptor.execute { … }` (was a bare `client.recordings`), so an expired JWT cookie triggers a re-login + retry like the rest of the app — and the refreshed cookie also fixes the subsequent recorded-HLS playback that `RecordedPlayer` cookie-injects. Threaded `ReloginInterceptor` into `CameraDetailScreen` from all 3 call sites (exposed `CamerasDataSource.interceptor`; `SignalTimelineContainer` already held one). Kept by me (not offloaded) — auth-sensitive + sits on the P1 composition. Build + 124 tests green. **Offload note:** P2 → pi/gpt-5.5 (5/5, scorecard logged); P1/P3 kept on Opus (Lead keystone + security). glm-5.2 reserved for the bounded LOW-severity fixes next.

## [2026-06-18] Default tab → Cameras (was Timeline)

**Context**: Owner: "I want the opening tab to be Cameras — most of the time I want to see live, and I can nav to Timeline to see events." Reverses the earlier "Timeline = default tab" choice from the Signal redesign.

**Decision**: `RootView.selectedTab` initial value `.timeline` → `.cameras`. Notification deep-links still override per-tap (`pendingEventID` → Timeline, `pendingCamera` → Cameras), so alert taps are unaffected. One-line change.

## [2026-06-18] Thumbnail "updated" chip = CONFIDENT refresh (content change), not fetch attempt

**Context**: Owner on build 7/8: the cameras-page "updated Ns ago" chip reset to ~0s on every poll and on tap-in/out, lying about freshness — it showed when a refresh was *attempted*, not when the frame *actually* changed (and a stuck/cached `latest.jpg` looked perpetually fresh). Wanted Apple-Home behavior: the time the image was *confidently* last refreshed.

**Decision**: `ThumbnailService.liveSnapshot(_:)` now SHA-256s the fetched frame bytes and keeps a per-camera+size `liveness` map (key = `url.path` + the `h` size param, ignoring the `_t` buster). Identical bytes → returns the PRIOR `lastChangedAt` (chip counts up, honest); changed bytes → `now`. Because the timestamp lives in the **actor**, not the tile's `@State`, it **survives tile recycling on revisit** (no reset on tap-in/out). `SignalSnapshot` live tiles use this; static event snapshots keep the one-shot `imageAtURL` path. SHA-256 (not `Data.hashValue`) so a real new frame is never mistaken for unchanged (no seeded-hash collision). Independently code-reviewed (concurrency + key-disambiguation confirmed; collision concern → SHA-256). Build green, 134 tests. **Device-verified** — and the honest chip will also reveal if a frame is genuinely stuck server-side.

## [2026-06-27] Recorded playback — root cause was a Frigate /vod 503, not the app

**Context**: First real on-device test of recorded `/vod` playback failed "Couldn't Play Recording — resource unavailable" while Frigate's OWN app played the same footage. Chased it across builds 20–25 with TWO confident-but-wrong guesses (the day-long range starting before retention; a missing Authorization header). Both were wrong.

**Decision / what actually fixed it**: Stopped guessing and instrumented — on failure, re-fetch the SAME `/vod` URL via `URLSession.shared` (the working API path) and surface the real HTTP status + Content-Type + body (`RecordedPlayer.probeVOD` + `diagnose`). That returned **HTTP 503 "Service Temporarily Unavailable" (HTML)** even via the working path → not auth, not AVPlayer, not a URL bug. Root cause: the app requested the WHOLE footage extent (~6.5h) as one VOD; Frigate's nginx-vod 503s on a giant range (its own UI requests small windows). **Fix = bound `/vod` to a ~2h window around the scrub target, rebuilding the player when scrubbing outside it** (`CameraScrubberViewModel.seek` + `vodRange`; commit 197a620). Plays now.

**Two real fixes that landed along the way (keep them — needed for non-cookie auth)**: (1) AVPlayer's HLS loader sends neither cookies nor the Authorization header — `RecordedPlayer` now injects BOTH (cookie host-matched + `Authorization: Bearer/Basic` from `FrigateClient.authorizationHeader`) onto the `AVURLAsset`, matching the API; cookie-only fails bearer/basic/auth-proxy setups. (2) `playheadDate` is derived from the player's OWN VOD window (`RecordedPlayer.currentDate`) and the scrubber center is USER-authoritative — a loading/failed player reports fraction-0 (= window start), and letting that drive the scrubber yanked the playhead to midnight after every seek. Decoupling killed the "jumps to midnight" symptom.

**Meta-lesson (worth repeating)**: after a confident fix fails, INSTRUMENT to get the real error before the next attempt — the URLSession probe ended a multi-build guessing chain in one step. Same lesson as the thumbnail-rewind chase.

## [2026-06-24/27] Model B fixed-center scrubber (owner pick) + scrub preview

**Context**: Owner: the bottom timeline bar acted like "a map you pan + tap," not a video scrubber you drag; the playhead circle was decorative + ugly; changing the period didn't jump to "now". Then wanted a Frigate/Scrypted motion preview while dragging.

**Decision (scrubber, hdeck `refrigate/20260624-timeline-bar`, owner picked Model B "fixed-center / Apple-Home")**: `ZoomableScrubber` rewritten — playhead PINNED at center = the scrub/playback position; drag the strip and footage/ticks/ruler slide under it (the playhead is center by construction since the window is symmetric around the scrub time). Scrub commits on RELEASE (`onScrub(date, isFinal)`); period chips are NOW-ANCHORED (jump to live edge at that zoom); detection ticks CLUSTER (`FootageScrubberBuilder.clusterTicks`) so bursts don't overlap; the big knob → a clean vertical line. Removing the `.refreshable` I'd added (for cold-start recovery) fixed a separate fast-scroll jitter — a pull-to-refresh control fights a fling; recovery is now a tappable banner.

**Decision (scrub preview, build 26, d69671e — researched via an 8-agent pass)**: source = Frigate's purpose-built `GET /api/<cam>/start/<unix>/end/<unix>/preview.mp4` (small, keyframe-dense; uses pre-gen hourly previews + current-hour frames). New `PreviewPlayer` (muted, PAUSED, seeked by fraction of the clip's OWN compressed duration — not wall-clock; same auth + bounded-range as `RecordedPlayer`). UX = Frigate-style MAIN-SURFACE moving preview as a non-interactive overlay shown ONLY when the preview has a decodable frame (never flashes black); on release the overlay stays up until the recorded player is `.playing` (no black gap). Graceful: no preview → the bar just moves. **Needs previews ENABLED in Frigate** (config, like record/snapshots) — owner confirmed they are.

## [2026-06-22] Cold-start cache — experimental, flag-gated (default OFF)

**Context**: Owner wanted the Cameras grid to render last-known cameras + thumbnails instantly on a cold start (instead of a spinner), then refresh — testable against current behavior.

**Decision**: Persist the camera list (`CameraListCache`, per-server) + thumbnails (`ThumbnailDiskCache`, LRU) to disk; on launch render the grid from disk then refresh in place. Behind `FeatureFlags.coldStartCache` (UserDefaults, **default OFF** → today's behavior byte-for-byte) so it A/Bs in one build via a Settings ▸ Experimental toggle. On a branch (`cold-start-thumbnail-cache`). Still experimental — not promoted to base.
