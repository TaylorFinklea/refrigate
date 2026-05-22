---
name: set-up-fork
description: "Re-base a Refrigate clone onto the user's own Apple Developer account — rebrand the bundle identifiers, point the Home Assistant add-on repository at the fork, build, and walk through the Apple-portal steps only a human can do. Use when the user asks to set up the fork, run their own copy of Refrigate, or make this repo their own."
---

# Set up a Refrigate fork

Refrigate is built around one Apple Developer account. To run a copy, a forker
re-bases the app onto their own account. This skill does the mechanical parts
and tells the user the parts only they can do.

`FORKING.md` at the repo root is the human reference for this same process —
read it for detail; this skill is the executable version.

## What you (the agent) can and cannot do

- **You can**: rebrand identifiers, edit files, run builds, commit.
- **You cannot**: anything in Apple's Developer portal (App IDs, the App Group,
  the APNs key) or Xcode's Archive / TestFlight upload — those need a browser,
  the user's Apple login, and the Mac GUI. Hand those to the user and wait.

Do not invent values (bundle IDs, Team IDs, URLs) — ask the user for each.

## Steps

### 1. Check prerequisites

Confirm with the user that they have:

- An **Apple Developer Program** membership ($99/yr). **If they don't, stop** —
  push notifications are impossible without it.
- A Mac with Xcode 26+, `xcodegen`, and `xcbeautify`.
- A Frigate instance publishing to MQTT, and Home Assistant (for the notifier).

### 2. Get their bundle identifier

Ask the user for a reverse-DNS bundle identifier for their app, e.g.
`com.theirname.refrigate`. If they're unsure, explain it's typically their
domain reversed plus `refrigate`. Do not pick one for them.

### 3. Rebrand

From the repo root, run `scripts/rebrand.sh <their.bundle.id>`. It rewrites the
app/extension/test bundle IDs, the App Group, the Keychain service names, the
log subsystem, and the notifier's `apns_topic` across the iOS project and the
notifier config. Show the user `git diff --stat`.

(If it reports 0 files changed, the repo is already rebranded — skip this.)

### 4. Point the add-on repository at their fork

Ask for their fork's GitHub URL. Update the `url:` field in **both**
`repository.yaml` and `notifier/config.yaml` to it.

### 5. Apple Developer portal — hand this to the user

These cannot be automated. Tell the user to do the following at
developer.apple.com → Certificates, Identifiers & Profiles, and wait:

1. App ID for `<their.bundle.id>` — enable **Push Notifications** + **App Groups**.
2. App ID for `<their.bundle.id>.NotificationService` — enable **App Groups**.
3. App Group `group.<their.bundle.id>` — create it, assign to both App IDs.
4. An **APNs Auth Key** (Keys → ＋, "Apple Push Notifications service") —
   download the `.p8` (downloadable once) and note the **Key ID**.
5. Their **Team ID** (top-right of the portal, or Membership details).
6. In App Store Connect, create the app record (needed for TestFlight).

### 6. Verify the build

Run `make generate`, then `make test`. The simulator build and tests do not
need the Team ID, so this confirms the rebrand is internally consistent. Both
should pass (a few minutes). If `make test` fails, investigate before moving on.

### 7. Commit

Commit the rebrand and the URL changes with a clear message. Do **not** push —
let the user review and push to their own fork.

### 8. Hand off the rest

Summarize what's done, then point the user at the steps only they can finish
(see `FORKING.md` and `notifier/DOCS.md`):

- `export DEVELOPMENT_TEAM=<their Team ID>`, then Archive in Xcode → TestFlight.
- Add their fork's URL as a custom add-on repository in Home Assistant, install
  **Refrigate Notifier**, and configure it with their APNs key + Key ID + Team ID.

## Notes

- The `.docs/ai/` and `docs/superpowers/` folders are the original author's
  development history; `rebrand.sh` leaves them untouched. Ignore or delete them.
- The fork needs nothing from the original author — no shared key, no relay.
  It is fully independent: their Apple account, their key, their infrastructure.
