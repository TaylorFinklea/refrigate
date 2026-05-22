#!/usr/bin/env bash
# Home Assistant add-on entrypoint. Translates the add-on options the
# Supervisor writes to /data/options.json into the environment variables the
# refrigate-notifier binary expects, then execs it.
set -euo pipefail

OPTIONS=/data/options.json

# opt <key> -> the option's value, or "" when unset.
opt() { jq -r --arg k "$1" '.[$k] // ""' "$OPTIONS"; }

# APNs — materialise the pasted .p8 key into a file the notifier can read.
APNS_KEY_FILE=/data/apns_key.p8
opt apns_key > "$APNS_KEY_FILE"
chmod 600 "$APNS_KEY_FILE"
export APNS_KEY_PATH="$APNS_KEY_FILE"
export APNS_KEY_ID="$(opt apns_key_id)"
export APNS_TEAM_ID="$(opt apns_team_id)"
export APNS_TOPIC="$(opt apns_topic)"

# Frigate
export FRIGATE_URL="$(opt frigate_url)"
export FRIGATE_USERNAME="$(opt frigate_username)"
export FRIGATE_PASSWORD="$(opt frigate_password)"

# Notifier — when registration_secret is left blank, generate one on first run,
# persist it across restarts, and log it so it can be entered in the iOS app.
reg_secret="$(opt registration_secret)"
if [ -z "$reg_secret" ]; then
    secret_file=/data/registration_secret
    if [ ! -s "$secret_file" ]; then
        head -c 24 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' > "$secret_file"
        chmod 600 "$secret_file"
    fi
    reg_secret="$(cat "$secret_file")"
    echo "[refrigate-notifier] registration secret (enter this in the iOS app): ${reg_secret}"
fi
export REGISTRATION_SECRET="$reg_secret"
export PUBLIC_URL="$(opt public_url)"
export MQTT_TOPIC="$(opt mqtt_topic)"
export DB_PATH="/data/notifier.db"
export LISTEN_ADDR=":8080"

# MQTT — a manually-set broker wins; otherwise discover Home Assistant's broker
# (the Mosquitto add-on) through the Supervisor, the same source Frigate uses.
manual_broker="$(opt mqtt_broker)"
if [ -n "$manual_broker" ]; then
    export MQTT_BROKER="$manual_broker"
    export MQTT_USERNAME="$(opt mqtt_username)"
    export MQTT_PASSWORD="$(opt mqtt_password)"
    echo "[refrigate-notifier] MQTT broker ${MQTT_BROKER} (from add-on options)"
else
    svc="$(curl -fsSL -H "Authorization: Bearer ${SUPERVISOR_TOKEN:-}" \
        http://supervisor/services/mqtt 2>/dev/null || true)"
    if [ -n "$svc" ] && [ "$(echo "$svc" | jq -r '.result')" = "ok" ]; then
        host="$(echo "$svc" | jq -r '.data.host')"
        port="$(echo "$svc" | jq -r '.data.port')"
        scheme=tcp
        [ "$(echo "$svc" | jq -r '.data.ssl')" = "true" ] && scheme=ssl
        export MQTT_BROKER="${scheme}://${host}:${port}"
        export MQTT_USERNAME="$(echo "$svc" | jq -r '.data.username // ""')"
        export MQTT_PASSWORD="$(echo "$svc" | jq -r '.data.password // ""')"
        echo "[refrigate-notifier] MQTT broker ${MQTT_BROKER} (from Home Assistant)"
    else
        echo "[refrigate-notifier] no MQTT broker: enable the MQTT integration or set the 'mqtt_broker' option" >&2
        exit 1
    fi
fi

exec refrigate-notifier
