# Phase 2 — Push Notifications

**Status:** Spec under review
**Date:** 2026-05-20
**Owner:** taylor.finklea@gmail.com
**Builds on:** v0.1 (Phases 1A/1B/1C — connection, live view, events feed)
**Milestone:** M2 "Notifications"

## Vision

Deliver the feature that motivated the whole project: **first-class push notifications**. When Frigate flags an alert — a person at the front door, a car in the driveway — the user's iPhone gets a rich push with the snapshot on the lock screen, and tapping it lands directly on that event. This replaces the Frigate PWA's weak web-push notifications.

## Goals

- A Frigate **alert** produces an APNs push within seconds.
- The notification shows the **detection snapshot** on the lock screen, not just text.
- Tapping the notification **deep-links to the Event Detail** screen for that event.
- The notification text is meaningful: object, camera, zone ("Person — Front Door · driveway").
- The whole thing is **self-hosted** — no third-party push relay, no cloud account beyond Apple's APNs.
- Setup is documented and reproducible: a container drops into the user's existing Frigate `docker-compose`.

## Non-Goals (deferred to a Phase 2.1 follow-up)

- Interactive notification **actions** (Mute Camera, Mark Reviewed, View Live buttons).
- **Per-device / per-camera notification filtering** and do-not-disturb windows.
- **Critical alerts** (bypass silent mode) — needs a separate Apple entitlement request.
- Notifying on plain detections — Phase 2 notifies on **alerts only**.
- Android / web push.

## Confirmed Context (from brainstorming 2026-05-20)

- The user has a **paid Apple Developer Program** membership.
- Frigate **already publishes to an MQTT broker**.
- Notification trigger: **alerts only** (`frigate/reviews`, `severity: alert`).
- The notifier service runs **as a container on the same Docker host as Frigate**.

## System Architecture

```
┌──────────┐  MQTT frigate/reviews   ┌─────────────────────────────┐
│ Frigate  │ ──────────────────────▶ │  Notifier (Go container)    │
│          │ ◀── GET snapshot ────── │   mqtt:   subscribe+decode  │
│ MQTT     │                         │   filter: severity == alert │
│ broker   │                         │   store:  SQLite tokens     │
└──────────┘                         │   apns:   HTTP/2 token auth │
                                      │   http:   /devices /snapshot│
                                      └──────────┬──────────────────┘
                                                 │ APNs push
                                                 ▼
                                          Apple Push Service
                                                 │
                                                 ▼
                                       ┌──────────────────────┐
                                       │ iOS device           │
                                       │  Notification Service│
                                       │  Extension           │
                                       │   → downloads snapshot│
                                       │   → attaches image    │
                                       │  Refrigate app        │
                                       │   → tap → Event Detail │
                                       └──────────────────────┘

iOS app ── POST /devices {apnsToken} ──▶ Notifier
```

The **APNs payload + the `/devices` registration API** are the contract between the two subsystems. They are specified precisely below so Plan 2A (notifier) and Plan 2B (iOS) can be built independently.

## Decomposition: one spec, two implementation plans

| Plan | Subsystem | Independently testable? |
|---|---|---|
| **2A** | Go notifier service | Yes — against the APNs **sandbox** with a synthetic MQTT message |
| **2B** | iOS push integration | Needs 2A deployed to be end-to-end; unit-testable in isolation |

Build order: **2A then 2B**. Each gets its own implementation plan via `writing-plans`.

---

## Subsystem A — The Notifier Service

A single-binary Go service, shipped as a Docker image, added to the user's Frigate `docker-compose.yml`.

### Repo location

```
notifier/
├── cmd/refrigate-notifier/main.go      # entrypoint, config, wiring
├── internal/
│   ├── config/config.go                # env-var config (12-factor)
│   ├── mqtt/subscriber.go              # MQTT connect + frigate/reviews decode
│   ├── review/review.go                # ReviewMessage types + alert-onset logic
│   ├── frigate/client.go               # authenticated Frigate API client (snapshot fetch)
│   ├── apns/client.go                  # APNs HTTP/2 client, JWT (.p8) token auth
│   ├── store/store.go                  # SQLite device-token store
│   ├── notify/dispatcher.go            # review alert → payload → fan-out to devices
│   └── http/server.go                  # POST /devices, GET /snapshot/<id>, GET /healthz
├── go.mod
├── Dockerfile
└── README.md                           # install: compose snippet + env vars
```

### Configuration (environment variables)

| Var | Purpose |
|---|---|
| `MQTT_BROKER` | MQTT broker URL, e.g. `tcp://mosquitto:1883` |
| `MQTT_USERNAME` / `MQTT_PASSWORD` | MQTT auth (optional) |
| `MQTT_TOPIC` | default `frigate/reviews` |
| `FRIGATE_URL` | base URL for snapshot fetches, e.g. `http://frigate:5000` |
| `FRIGATE_USERNAME` / `FRIGATE_PASSWORD` | Frigate login for the snapshot fetch (omit if the configured URL needs no auth) |
| `APNS_KEY_PATH` | path to the `.p8` APNs auth key (mounted into the container) |
| `APNS_KEY_ID` | APNs key ID |
| `APNS_TEAM_ID` | Apple Developer Team ID |
| `APNS_TOPIC` | the app bundle ID, `app.refrigate.Refrigate` |
| `APNS_ENVIRONMENT` | `sandbox` or `production` |
| `REGISTRATION_SECRET` | shared secret gating `POST /devices` |
| `PUBLIC_URL` | the notifier's externally reachable base URL (used to build `/snapshot` URLs) |
| `LISTEN_ADDR` | default `:8080` |
| `DB_PATH` | SQLite file path, default `/data/notifier.db` |

### MQTT — the `frigate/reviews` contract

Frigate 0.14+ publishes a JSON message to `frigate/reviews` on every review-segment change:

```json
{
  "type": "new",
  "before": { "...": "..." },
  "after": {
    "id": "1779270687.850353-nqcwdb",
    "camera": "front_door",
    "start_time": 1779270687.85,
    "end_time": null,
    "severity": "alert",
    "thumb_path": "/media/frigate/clips/review/...",
    "data": {
      "detections": ["1779270687.111-aaa", "1779270690.222-bbb"],
      "objects": ["person"],
      "sub_labels": [],
      "zones": ["driveway"],
      "audio": []
    }
  }
}
```

**Alert-onset trigger.** The notifier sends a push when a review item *becomes* an alert:
- `type == "new"` and `after.severity == "alert"`, OR
- `type == "update"` and `before.severity != "alert"` and `after.severity == "alert"` (a detection upgraded to an alert).

It **de-duplicates by review `id`** — each review item produces at most one push, tracked in an in-memory set with a TTL (a review id seen in the last hour is not re-notified).

### Snapshot handling

On an alert, the notifier:
1. Takes the first event id from `after.data.detections`.
2. Fetches `GET {FRIGATE_URL}/api/events/<id>/snapshot.jpg` (authenticated — logs in with `FRIGATE_USERNAME`/`PASSWORD` to obtain the cookie, same JWT flow the iOS app uses; the token is cached and refreshed on 401).
3. Caches the JPEG in memory keyed by review id, with a short TTL (10 minutes).
4. Builds the APNs `imageURL` as `{PUBLIC_URL}/snapshot/<reviewId>?t=<nonce>` where `<nonce>` is a random per-notification token also held alongside the cached image.
5. `GET /snapshot/<reviewId>?t=<nonce>` serves the cached JPEG if the nonce matches; 404 otherwise. No Frigate auth involved — the iOS Notification Service Extension just needs the notifier URL.

If the detection list is empty or the snapshot fetch fails, the push is still sent — text-only, no image.

### APNs

- HTTP/2 to `api.push.apple.com` (production) or `api.sandbox.push.apple.com` (sandbox), chosen by `APNS_ENVIRONMENT`.
- **Token-based auth**: a JWT signed with the `.p8` key (ES256), `kid` = key ID, `iss` = team ID, refreshed every ~40 minutes.
- One request per device token. Failed tokens with status 410 ("Unregistered") are deleted from the store.
- Library: `github.com/sideshow/apns2` (mature, token-auth support).

### Device-token store (SQLite)

```sql
CREATE TABLE devices (
  token       TEXT PRIMARY KEY,   -- APNs device token (hex)
  environment TEXT NOT NULL,      -- 'sandbox' | 'production'
  created_at  INTEGER NOT NULL,
  last_seen   INTEGER NOT NULL
);
```

### HTTP API

| Endpoint | Purpose |
|---|---|
| `POST /devices` | Register/refresh a device token. Body `{ "token": "...", "environment": "sandbox\|production" }`. Requires header `X-Registration-Secret: <REGISTRATION_SECRET>`. Upserts into the store. |
| `DELETE /devices/{token}` | Deregister (on sign-out). Same secret header. |
| `GET /snapshot/{reviewId}?t=<nonce>` | Serves the cached alert snapshot JPEG. No auth — the nonce is the capability. |
| `GET /healthz` | Liveness — `200 OK` when MQTT is connected. |

### Notifier testing

- **Go unit tests:** review-message decoding (new/update/end, alert vs detection, the upgrade transition), alert-onset + dedup logic, APNs payload construction, SQLite upsert/delete, the `/snapshot` nonce check.
- **APNs client:** tested against a mock HTTP/2 server; one manual integration pass against the real APNs **sandbox**.
- **MQTT:** the subscriber tested by publishing canned `frigate/reviews` JSON to a local broker (or by calling the decode+dispatch path directly with fixture messages).

---

## Subsystem B — The iOS Push Integration

### New app capability + target

- **Push Notifications** capability on the `app.refrigate.Refrigate` target.
- A new **Notification Service Extension** target, `RefrigateNotificationService` (bundle id `app.refrigate.Refrigate.NotificationService`). Its single job: on a push with `mutable-content: 1`, download the JPEG from `refrigate.imageURL` and attach it as the notification's media attachment.
- An **App Group** (`group.app.refrigate`) so the app and the extension share the notifier URL (the extension needs no other app state).

### Registration flow

1. After the app has an active server connection, it calls `UNUserNotificationCenter.requestAuthorization` (alert + sound).
2. On grant, `registerForRemoteNotifications`; the `didRegisterForRemoteNotificationsWithDeviceToken` delegate yields the APNs token.
3. The app `POST`s `{ token, environment }` to `{notifierURL}/devices` with the `X-Registration-Secret` header.
4. `environment` is `sandbox` for debug builds, `production` for release (`#if DEBUG`).
5. Sign-out `DELETE`s the token.

### Settings — Notifications section

A new section in `SettingsScreen`:
- **Notifier URL** text field (e.g. `https://frig.finklea.ninja/notifier`).
- **Registration secret** secure field.
- **Enable notifications** toggle — drives the authorization request + registration.
- A status row: "Registered" / "Not registered" / the last error.

The notifier URL + secret persist: URL in `UserDefaults` (shared via the App Group so the extension can read it), secret in Keychain.

### Notification payload handling

The APNs payload (see contract below) carries `refrigate.eventId`. When the user taps a notification:
- `UNUserNotificationCenterDelegate.didReceive` extracts `eventId`.
- The app routes to the **Event Detail** screen for that event. Since the event may not be in the SwiftData cache yet, Event Detail must support construction from an `eventId` alone — it fetches the event from `/api/events/<id>` if not cached. (This is a small generalization of the existing `EventDetailScreen`, which currently requires a `CachedEvent`.)
- A `NotificationRouter` (`@Observable`, owned by `RootView`) holds a `pendingEventId`; `RootView` observes it and pushes Event Detail on the Events tab.

### iOS testing

- **Unit tests:** `NotificationRouter` (payload → pendingEventId), the registration view-model (success / failure / deregister), the environment selection (`#if DEBUG`).
- The Notification Service Extension's download/attach logic is thin; covered by manual smoke (a real push from the 2A sandbox).

---

## The Contract — APNs Payload

The notifier sends, and the iOS app + extension consume, exactly this shape:

```json
{
  "aps": {
    "alert": {
      "title": "Person — Front Door",
      "body": "person in driveway"
    },
    "sound": "default",
    "mutable-content": 1,
    "category": "FRIGATE_ALERT"
  },
  "refrigate": {
    "reviewId": "1779270687.850353-nqcwdb",
    "camera": "front_door",
    "eventId": "1779270687.111-aaa",
    "imageURL": "https://frig.finklea.ninja/notifier/snapshot/1779270687.850353-nqcwdb?t=a1b2c3"
  }
}
```

- `title`: `"<Object> — <Pretty Camera Name>"`. Object and camera name are title-cased (the notifier replicates the small `displayName` transform).
- `body`: `"<objects joined> in <zones joined>"`, or just the objects if no zones.
- `eventId`: the first detection event — the deep-link target.
- `imageURL`: the notifier's tokenized snapshot URL; omitted entirely when no snapshot is available (the extension then shows a text-only notification).
- `category`: `FRIGATE_ALERT` — reserved for the actions added in Phase 2.1.

## Prerequisites (Apple Developer portal — done by the user, spelled out in Plan 2A)

1. On the `app.refrigate.Refrigate` App ID, enable the **Push Notifications** capability.
2. Create an **APNs Auth Key** (`.p8`); record the **Key ID** and the **Team ID**.
3. Register the extension bundle id `app.refrigate.Refrigate.NotificationService`.
4. Create the App Group `group.app.refrigate` and assign it to both the app and the extension.

## Deployment

- The notifier ships as a multi-arch Docker image. The README gives a `docker-compose.yml` snippet that drops alongside Frigate's services, mounting the `.p8` key and a volume for the SQLite DB.
- The notifier is exposed through the user's existing nginx reverse proxy at a path (e.g. `frig.finklea.ninja/notifier/`) so both `/devices` and `/snapshot` are reachable from the iOS device over the internet.

## Risks

| Risk | Mitigation |
|---|---|
| APNs sandbox vs production token mismatch (a sandbox token rejected by the production endpoint) | The device sends its `environment`; the notifier records it per-token and sends each token to the matching APNs endpoint. |
| The notifier's snapshot fetch needs Frigate auth, and the cookie expires | The notifier caches the JWT and re-logs-in on a 401, the same pattern as the iOS `ReloginInterceptor`. |
| `frigate/reviews` message shape varies across Frigate versions | Decode defensively (every field optional with sensible fallback); README documents the tested Frigate version. |
| Notification Service Extension has a tight time + memory budget | The only work is one HTTP GET of a small JPEG from the notifier; well within budget. On timeout the OS shows the text-only notification. |
| Exposing the notifier publicly | `/devices` is gated by the registration secret; `/snapshot` by an unguessable per-notification nonce with a short TTL. No camera footage or tokens are exposed without a secret or nonce. |
| Duplicate pushes from MQTT redelivery / update churn | Dedup by review id with a TTL set. |

## Acceptance Criteria

**Plan 2A (notifier) done when:**
- `docker compose up` starts the notifier; `/healthz` is green once MQTT connects.
- A synthetic `frigate/reviews` alert message produces an APNs push to a registered sandbox token (verified against the APNs sandbox).
- `/snapshot/<id>?t=<nonce>` serves the cached JPEG; wrong/absent nonce → 404.
- `POST /devices` without the secret → 401; with it → token stored.
- Go unit tests pass.

**Plan 2B (iOS) done when:**
- The app requests notification permission and registers; the token reaches the notifier.
- A real Frigate alert produces a push on the device showing the snapshot on the lock screen.
- Tapping the push opens Event Detail for that event.
- The Settings → Notifications section shows registration status and lets the user enter the notifier URL + secret.
- Sign-out deregisters the token.

**M2 milestone met** when both plans are done and a real alert end-to-end produces a rich, tappable notification on the user's iPhone.

---

*Phase 2.1 (notification actions, per-camera filtering, critical alerts) is specified separately after M2 ships.*
