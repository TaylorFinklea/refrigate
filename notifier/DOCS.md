# Refrigate Notifier

Relays Frigate **review alerts** to the Refrigate iOS app as Apple Push
Notifications.

It subscribes to Frigate's `frigate/reviews` MQTT topic, and on each new
**alert** it fetches the detection snapshot, caches it, and sends an APNs push
(with the snapshot as a lock-screen image) to every registered device.

```
Frigate ──MQTT──▶ Refrigate Notifier ──APNs──▶ your iPhone
```

## Prerequisites

- **Frigate** running and publishing to MQTT (it already does if you use the
  Frigate Home Assistant add-on with the MQTT integration).
- Frigate configured to raise **review alerts** (severity `alert`) for the
  cameras/zones you want notified — the notifier acts only on alert onsets, not
  on plain detections, so a detection-only event pushes nothing.
- **Snapshots enabled** in Frigate for those objects, if you want the detection
  image on the lock screen. The notifier fetches it by event id from Frigate's
  `/api/events/<id>/snapshot.jpg`; with snapshots off the push still arrives,
  just text-only.
- The **MQTT integration** configured in Home Assistant (the Mosquitto
  add-on), or a broker you can point at manually.
- An **Apple Developer account** with:
  - Push Notifications enabled on the `dev.finklea.refrigate` App ID.
  - An **APNs Auth Key** (`.p8`) — note its **Key ID** and your **Team ID**.

## Installation

1. In Home Assistant, go to **Settings → Add-ons → Add-on Store**.
2. From the ⋮ menu, choose **Repositories**, and add this repository's URL.
3. Install **Refrigate Notifier** from the store.
4. Fill in the configuration (below), then **Start** the add-on.

## Configuration

Most options are defaulted or auto-detected. In a typical Home Assistant
setup you set **four**: `apns_key`, `apns_key_id`, `apns_team_id`, and
`public_url`.

| Option | Notes |
|--------|-------|
| `apns_key` | **Required.** The contents of your APNs `.p8` key — see below. |
| `apns_key_id` | **Required.** The 10-character Key ID of that key. |
| `apns_team_id` | **Required.** Your Apple Developer Team ID. |
| `public_url` | **Required.** The notifier's externally reachable base URL — e.g. `https://frig.example.com/notifier`. |
| `apns_topic` | The app bundle ID. Defaults to `dev.finklea.refrigate`. |
| `frigate_url` | Base URL of Frigate. Defaults to `http://ccab4aaf-frigate:5000` (the official Frigate add-on); change it if your Frigate runs elsewhere. |
| `frigate_username` / `frigate_password` | Only if your Frigate requires a login. |
| `registration_secret` | Leave blank: the add-on generates one **on first start only** and prints it in the log — copy that into the iOS app. Subsequent restarts reuse the stored value silently. Set it explicitly only to pin a specific value. To rotate, see "Rotating the registration secret" below. |
| `mqtt_topic` | Frigate's review topic. Defaults to `frigate/reviews`. |
| `mqtt_broker` / `mqtt_username` / `mqtt_password` | Leave blank to use Home Assistant's MQTT broker automatically. Set only to point at a different broker. |

The APNs environment (sandbox vs production) is **not** configured here — the
iOS app reports it per device when it registers, and the notifier routes each
push accordingly.

### Pasting the APNs key

The `.p8` key is multi-line, so paste it using the add-on configuration's
**Edit in YAML** toggle, as a block scalar:

```yaml
apns_key: |
  -----BEGIN PRIVATE KEY-----
  MIGTAgEAMBMGByqGSM49AgEGCCqGSM49AwEHBHkwdwIBAQQg...
  -----END PRIVATE KEY-----
```

### Exposing the notifier

The add-on serves its HTTP API on port **8080**. The `/devices` and
`/snapshot` endpoints must be reachable **from your iPhone over the internet**,
so put port 8080 behind the same reverse proxy as Frigate — for example at a
`/notifier/` path — and set `public_url` to that external address. Do **not**
use Home Assistant Ingress: the iOS app and its Notification Service Extension
are not Home-Assistant-authenticated.

## In the iOS app

Open **Refrigate → Settings → Notifications**, enter the `public_url` and the
registration secret (printed in the add-on's startup log), and turn **Enable
Notifications** on. The status row should read "Registered".

## Rotating the registration secret

The auto-generated secret is logged only on the boot that created it; on
subsequent restarts the add-on uses the persisted value silently. If you
ever need to rotate (e.g. you accidentally pasted the log into a public
chat):

1. Stop the **Refrigate Notifier** add-on.
2. Remove the stored value: `rm /data/registration_secret` (via the
   Terminal & SSH add-on, or the SSH add-on of your choice).
3. Start the add-on again. The startup log will print a new secret.
4. In the iOS app, **Settings → Notifications**, paste the new secret.
   The "Retry Registration" button will re-handshake with the notifier.

## Troubleshooting

- **Add-on log says "no MQTT broker"** — configure the MQTT integration in
  Home Assistant, or set `mqtt_broker` manually.
- **No pushes arrive** — confirm the app shows "Registered" in Settings →
  Notifications and the add-on log shows the push being sent. The sandbox vs
  production APNs environment is chosen automatically per device; if the log
  shows the notifier auto-correcting an environment, that's normal on a
  Debug→TestFlight transition.
- **`/readyz` returns 503** — the MQTT broker is down or unreachable. The
  notifier auto-reconnects but won't deliver pushes until it does.
- **Snapshot missing from the push** — confirm `public_url` is reachable from
  the internet (test over cellular, not just LAN) and resolves to port 8080, and
  that Frigate has **snapshots enabled** for the detected object. The image is
  fetched by event id from Frigate, so no stored snapshot means a text-only push.
- **`POST /devices` rejected** — the registration secret in the app must match
  the add-on's exactly; find the add-on's value in its startup log.
- **`POST /devices` returns 429** — the per-IP rate limit is 10 req/min. A
  legitimate client should never hit this; if you do, something is repeatedly
  re-registering.

## HTTP API

| Endpoint | Auth | Purpose |
|----------|------|---------|
| `POST /devices` | `X-Registration-Secret` header | register `{token, environment}` |
| `DELETE /devices/{token}` | `X-Registration-Secret` header | deregister |
| `GET /snapshot/{reviewID}?t=<nonce>` | nonce in the URL | the cached alert snapshot |
| `GET /healthz` | none | liveness — the process is running |
| `GET /readyz` | none | readiness — MQTT is connected, pushes are flowing |
