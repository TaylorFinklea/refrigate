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
