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
