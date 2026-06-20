# P1 — ConnectedSession composition root (bug-bash remediation, keystone)

Fixes the #1 architecture finding: `RootView.connectedView(for:)` builds
`FrigateHTTPClient` / `FrigateClient` / `ReloginInterceptor` / `ThumbnailService`
inline in the view body on every render. Because each container pins its *first*
dependency instance in `@State`, containers that first-init at different times
capture *different* instances → no shared thumbnail cache, divergent interceptor
state, per-render allocation churn, and a footgun every new surface inherits.

## Approach (SwiftUI-idiomatic "build once per identity")
1. **New `ConnectedSession`** (`@MainActor final class`, `ios/Refrigate/App/ConnectedSession.swift`):
   holds `profile`, `http` (FrigateHTTPClient struct), `client`, `interceptor`,
   `thumbnails` — built ONCE in its init. Moves the current `makeHTTPClient` +
   `makeInterceptor` logic into the init. (Not @Observable — the deps are
   immutable for the session's lifetime; a credential change recreates the whole
   session via identity, below.)
2. **New `ConnectedRoot` view** (private, in RootView.swift or its own file): holds
   `@State private var connected: ConnectedSession` built in its init from
   `(profile, session, keychain)`. Owns the `TabView` (moved out of RootView).
   Parent applies `.id("\(profile.id)-\(credentialRevision)")` so a profile switch
   OR credential update recreates ConnectedRoot → a fresh session. This REPLACES
   the per-container `.id(credentialRevision)` (the identity now lives one level up).
3. **RootView.connectedView** shrinks to: `ConnectedRoot(profile:, session:, keychain:,
   modelContainer:, selectedTab: $selectedTab, deepLinkEventID:$…, deepLinkCameraName:$…,
   onSignOut: signOut, onCredentialsUpdated: refreshCredentialConsumers).id("\(profile.id)-\(credentialRevision)")`.
4. **Containers**: keep their existing init params (interceptor/client/thumbnails),
   but ConnectedRoot passes `connected.interceptor` / `connected.client` /
   `connected.thumbnails` — now the SAME instances for all three. Minimal churn,
   shared graph. (Optional later polish: switch to `.environment(connected)`.)
5. Move `enum Tab` to file scope (private) so RootView + ConnectedRoot share it.
   Thread `selectedTab` as a `Binding` into ConnectedRoot (RootView still owns it
   for deep-link routing in `consumePendingDeepLink`).

## Keep / don't break
- Deep-link routing (`consumePendingDeepLink`, the `.onChange`/`.task` at RootView
  top level) stays in RootView (it gates on profileStore + sets selectedTab).
- `signOut`, `refreshCredentialConsumers` (credentialRevision bump), cookie clear —
  unchanged; the revision bump now recreates ConnectedRoot wholesale (cleaner).
- Settings tab takes `profile, session, keychain, …` — available in ConnectedRoot.
- `SignalTimelineContainer` needs `modelContainer` too — thread it through.

## Verify
- `cd ios && xcodebuild -project Refrigate.xcodeproj -scheme Refrigate -destination
  'platform=iOS Simulator,name=iPhone 16' -configuration Debug test` → green.
- Manual reasoning: all three tabs now share one ThumbnailService/FrigateClient;
  a credential update still swaps the graph (via the new `.id`).
- xcodegen regen needed (new ConnectedSession.swift file).

## Note (defer)
- After P2 deletes the dead camera-detail-timeline slice (the only `@Query` reader
  of `CachedEvent`), decide whether the `EventSyncService` SwiftData write path is
  still worth keeping — separate item, not part of P1.
