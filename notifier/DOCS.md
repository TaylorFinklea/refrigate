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

| Option | Required | Notes |
|--------|----------|-------|
| `frigate_url` | yes | Base URL of Frigate, reachable from the add-on — e.g. `http://<HA-IP>:5000`. |
| `frigate_username` / `frigate_password` | no | Only if your Frigate requires a login. Leave blank otherwise. |
| `apns_key` | yes | The contents of your APNs `.p8` key — see below. |
| `apns_key_id` | yes | The 10-character Key ID of that key. |
| `apns_team_id` | yes | Your Apple Developer Team ID. |
| `apns_topic` | yes | The app bundle ID. Default `dev.finklea.refrigate`. |
| `apns_environment` | yes | `production` for a TestFlight / App Store build, `sandbox` for a build run from Xcode. |
| `registration_secret` | yes | A long random string. The **same value** goes into the iOS app. |
| `public_url` | yes | The notifier's externally reachable base URL — e.g. `https://frig.example.com/notifier`. |
| `mqtt_topic` | no | Frigate's review topic. Default `frigate/reviews`. |
| `mqtt_broker` | no | Leave blank to use Home Assistant's MQTT broker automatically. Set (e.g. `tcp://host:1883`) only to override. |
| `mqtt_username` / `mqtt_password` | no | Only used alongside a manual `mqtt_broker`. |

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
`registration_secret`, and turn **Enable Notifications** on. The status row
should read "Registered".

## Troubleshooting

- **Add-on log says "no MQTT broker"** — configure the MQTT integration in
  Home Assistant, or set `mqtt_broker` manually.
- **No pushes arrive** — check `apns_environment` matches the build: a build
  run from Xcode registers as `sandbox`, a TestFlight build as `production`.
- **Snapshot missing from the push** — confirm `public_url` is reachable from
  the internet and resolves to port 8080.
- **`POST /devices` rejected** — the `registration_secret` in the app must
  match the add-on option exactly.

## HTTP API

| Endpoint | Auth | Purpose |
|----------|------|---------|
| `POST /devices` | `X-Registration-Secret` header | register `{token, environment}` |
| `DELETE /devices/{token}` | `X-Registration-Secret` header | deregister |
| `GET /snapshot/{reviewID}?t=<nonce>` | nonce in the URL | the cached alert snapshot |
| `GET /healthz` | none | liveness |
