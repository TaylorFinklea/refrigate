# Forking Refrigate

Refrigate is built around **one Apple Developer account** — the original
author's. There is no shared push relay and no shared APNs key: every
deployment is its own island. To run your own copy you re-base the app onto
your own Apple account. This is the whole process.

It takes a Mac, an Apple Developer Program membership, and maybe an hour.

## What you'll need

- An **Apple Developer Program** membership ($99/year) — required to send push
  notifications at all.
- A Mac with **Xcode 26+**, plus `xcodegen` and `xcbeautify`
  (`brew install xcodegen xcbeautify`).
- A running **Frigate** instance publishing to **MQTT**.
- **Home Assistant** — the notifier ships as an HA add-on. (It can also run as
  a plain Docker container; see [`notifier/DOCS.md`](notifier/DOCS.md).)

## 1. Fork and clone

Fork this repository on GitHub, then clone your fork.

## 2. Rebrand onto your own bundle identifier

The app is published as `dev.finklea.refrigate`. Choose your own reverse-DNS
identifier — e.g. `com.yourname.refrigate` — and run:

```bash
scripts/rebrand.sh com.yourname.refrigate
```

That rewrites the app, extension, and test bundle IDs, the App Group, the
Keychain service names, the log subsystem, and the notifier's `apns_topic`
default — everywhere they are functionally significant. Review with
`git diff` and commit.

(The `.docs/ai/` and `docs/superpowers/` folders are the original author's
development history and are intentionally left alone — ignore or delete them.)

## 3. Set up the Apple Developer portal

Under your account at [developer.apple.com](https://developer.apple.com) →
**Certificates, Identifiers & Profiles**:

1. **App ID** for `com.yourname.refrigate` — enable **Push Notifications** and
   **App Groups**.
2. **App ID** for `com.yourname.refrigate.NotificationService` — enable
   **App Groups**.
3. **App Group** `group.com.yourname.refrigate` — create it and assign it to
   both App IDs.
4. **APNs Auth Key** — under **Keys**, register a new key with **Apple Push
   Notifications service (APNs)**. Download the `.p8` (downloadable **once**)
   and note the **Key ID**.
5. Your **Team ID** is shown top-right, or under **Membership details**.
6. In **App Store Connect**, create the app record for your bundle ID (needed
   for TestFlight).

## 4. Build the app

Your Team ID is never committed — `ios/project.yml` reads it from the
environment:

```bash
export DEVELOPMENT_TEAM=YOURTEAMID
make generate
make test            # simulator build + unit tests
```

Then open `ios/Refrigate.xcodeproj` in Xcode, **Archive**, and distribute to
**TestFlight** (or run directly on your device).

## 5. Point the add-on repository at your fork

Edit the `url:` field in both `repository.yaml` and `notifier/config.yaml` to
your fork's GitHub URL, then commit and push. Your fork is now your own Home
Assistant custom add-on repository.

## 6. Install and configure the notifier

In Home Assistant, add your fork's URL as a custom add-on repository, install
**Refrigate Notifier**, and configure it with your APNs key, Key ID, and Team
ID. The full configuration reference is in [`notifier/DOCS.md`](notifier/DOCS.md).

## What you do NOT need from the original

Nothing. No shared APNs key, no relay, no account access — your fork is fully
independent: your Apple account, your key, your infrastructure. The original
author's deployment and yours never touch.

## Optional: rename the app itself

The `rebrand.sh` script changes identifiers, not the name "Refrigate" (the MIT
license lets you keep it). Renaming the app — the Xcode target, the scheme, the
display name — is a manual change to `ios/project.yml` and isn't covered here.
