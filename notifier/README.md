# refrigate-notifier

Bridges Frigate **review alerts** to Apple Push Notifications for the
Refrigate iOS app.

It subscribes to Frigate's `frigate/reviews` MQTT topic, and on each new
**alert** it fetches the detection snapshot, caches it, and sends an APNs
push (with the snapshot as a lock-screen image) to every registered device.

## Prerequisites

- Frigate publishing to an MQTT broker (`mqtt:` configured in Frigate).
- An Apple Developer account with:
  - Push Notifications enabled on the `app.refrigate.Refrigate` App ID.
  - An APNs Auth Key (`.p8`) — note its Key ID and your Team ID.

## Configuration (environment variables)

| Var | Required | Default | Purpose |
|-----|----------|---------|---------|
| `MQTT_BROKER` | yes | — | e.g. `tcp://mosquitto:1883` |
| `MQTT_USERNAME` / `MQTT_PASSWORD` | no | — | MQTT auth |
| `MQTT_TOPIC` | no | `frigate/reviews` | review topic |
| `FRIGATE_URL` | yes | — | e.g. `http://frigate:5000` |
| `FRIGATE_USERNAME` / `FRIGATE_PASSWORD` | no | — | omit if the URL needs no auth |
| `APNS_KEY_PATH` | yes | — | path to the mounted `.p8` key |
| `APNS_KEY_ID` | yes | — | APNs key ID |
| `APNS_TEAM_ID` | yes | — | Apple Team ID |
| `APNS_TOPIC` | yes | — | `app.refrigate.Refrigate` |
| `APNS_ENVIRONMENT` | yes | — | `sandbox` or `production` |
| `REGISTRATION_SECRET` | yes | — | shared secret for `POST /devices` |
| `PUBLIC_URL` | yes | — | the notifier's externally reachable base URL |
| `LISTEN_ADDR` | no | `:8080` | bind address |
| `DB_PATH` | no | `/data/notifier.db` | SQLite file |

## Running with Docker Compose

Add to your Frigate `docker-compose.yml`:

```yaml
  refrigate-notifier:
    build: ./notifier            # or image: refrigate-notifier:latest
    restart: unless-stopped
    environment:
      MQTT_BROKER: tcp://mosquitto:1883
      FRIGATE_URL: http://frigate:5000
      FRIGATE_USERNAME: notifier
      FRIGATE_PASSWORD: change-me
      APNS_KEY_PATH: /keys/AuthKey.p8
      APNS_KEY_ID: ABC123XYZ
      APNS_TEAM_ID: TEAM456789
      APNS_TOPIC: app.refrigate.Refrigate
      APNS_ENVIRONMENT: sandbox
      REGISTRATION_SECRET: pick-a-long-random-string
      PUBLIC_URL: https://frig.example.com/notifier
    volumes:
      - ./notifier-keys:/keys:ro
      - ./notifier-data:/data
    ports:
      - "8080:8080"
```

Expose `PUBLIC_URL` through your reverse proxy so `/devices` and
`/snapshot` are reachable from the iOS device.

## HTTP API

| Endpoint | Auth | Purpose |
|----------|------|---------|
| `POST /devices` | `X-Registration-Secret` header | register `{token, environment}` |
| `DELETE /devices/{token}` | `X-Registration-Secret` header | deregister |
| `GET /snapshot/{reviewID}?t=<nonce>` | nonce in URL | the cached alert snapshot |
| `GET /healthz` | none | liveness |

## Tested against

- Frigate 0.14.x (the `frigate/reviews` MQTT schema).
