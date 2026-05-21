# Refrigate Notifier

A Home Assistant add-on that bridges Frigate **review alerts** to Apple Push
Notifications for the Refrigate iOS app.

It subscribes to Frigate's `frigate/reviews` MQTT topic, and on each new
**alert** it fetches the detection snapshot, caches it, and sends an APNs push
(with the snapshot as a lock-screen image) to every registered device.

```
Frigate ──MQTT──▶ Refrigate Notifier ──APNs──▶ your iPhone
```

## Install

This directory is a Home Assistant add-on. The repository root carries a
`repository.yaml`, so the whole repo works as a custom add-on repository:

1. **Settings → Add-ons → Add-on Store → ⋮ → Repositories** — add this repo's
   GitHub URL.
2. Install **Refrigate Notifier** from the store.
3. Configure and start it.

See [`DOCS.md`](DOCS.md) for the full configuration reference, the Apple
Developer prerequisites, and how to expose the notifier to your iPhone.

## Layout

| Path | Purpose |
|------|---------|
| `config.yaml` | Add-on manifest — options schema, ports, MQTT service |
| `Dockerfile` | Builds the Go binary, assembles the add-on image |
| `run.sh` | Entrypoint — maps add-on options to the binary's env vars |
| `cmd/`, `internal/` | The Go notifier service (module `refrigate-notifier`) |

## Development

```sh
make notifier-test    # go test ./...
make notifier-build   # go build ./...
make notifier-image   # docker build the add-on image
```

The service is configured entirely through environment variables (the add-on's
`run.sh` sets them from the Supervisor's options). To run it outside Home
Assistant, build the image and override the entrypoint:

```sh
docker run --entrypoint /usr/local/bin/refrigate-notifier \
  -e MQTT_BROKER=tcp://mosquitto:1883 -e FRIGATE_URL=http://frigate:5000 \
  -e APNS_KEY_PATH=/keys/AuthKey.p8 -e APNS_KEY_ID=... -e APNS_TEAM_ID=... \
  -e APNS_TOPIC=dev.finklea.refrigate -e APNS_ENVIRONMENT=production \
  -e REGISTRATION_SECRET=... -e PUBLIC_URL=https://frig.example.com/notifier \
  -v ./keys:/keys:ro -v ./data:/data -p 8080:8080 refrigate-notifier
```

## Tested against

- Frigate 0.14.x (the `frigate/reviews` MQTT schema).
