# M2 Hardening — spec

**Status:** in progress (started 2026-05-30)
**Authored by:** Opus 4.7, agreed with user 2026-05-30
**Predecessor:** M2 (Plans 2A + 2B) code-complete on `main`; v0.1 tagged; v0.2 gated on phone verification.

## Goal

Land critical blockers + reliability fixes for both iOS and the Go notifier in one push so the phone verification has a chance of succeeding the first time, and the public-facing notifier is hardened before its reverse proxy goes live.

Driven by the 130 confirmed findings from the 2026-05-30 bug-sweep workflow (see workflow run `wf_0e4a13b1-c3f`).

## Scope decisions (user picks)

1. **APNs environment** — split entitlement files per Debug/Release; wire via `project.yml` `settings.configs.*.CODE_SIGN_ENTITLEMENTS`.
2. **/snapshot auth** — opaque event-ID + per-event nonce minted at alert time; expires when the cached snapshot evicts.
3. **Notifier refactor scope** — larger: thread `context.Context` everywhere, replace `log.Printf` with `log/slog`, use `errgroup` where sensible.
4. **Sequencing** — all blockers + reliability fixes in one push, then phone verify, then Phase 2 UX.

## Out of scope (Phase 2)

- iPad NavigationSplitView + sidebar TabView (deferred).
- Per-screen UX polish: pull-to-refresh, friendly error states, empty-state copy, ShareLink, accessibility labels on toolbar buttons, Settings credentials editor.
- Liquid Glass adoption.

## Commit plan

1. **iOS push hardening** — entitlement split + project.yml wiring; PushManager state machine; PushRegistrationClient timeout/retry; NSE timeout + cancellation; cold-start deep-link safety.
2. **iOS reliability** — EventSync prune fix; Frigate query encoding; WebRTC/HLS lifecycle hardening.
3. **notifier HTTP server hardening** — explicit `http.Server` timeouts; `MaxBytesReader` on /devices; per-IP rate-limit; graceful shutdown.
4. **notifier Frigate client correctness** — http.Client timeout; encoding/json login; URL escaping; singleflight; snapshot size cap + cache eviction.
5. **notifier APNs dispatcher + structured logging** — empty-eventId guard; widened Pusher.Send (`SendResult{StatusCode, ApnsID, Reason}`); 410 → delete; 400 → swap env + persist; structured slog of status/apns-id/reason; small retry on 429/5xx; MQTT lifecycle logging; /readyz.
6. **notifier /snapshot nonce auth** — random 128-bit nonce minted alongside cached snapshot; validate on GET; document rotation; update APNs payload builder.
7. **notifier refactor: ctx + slog + errgroup + worker pool** — threading; structured logging migration; bounded MQTT dispatch worker pool.
8. **notifier SQLite WAL + busy_timeout** — DSN pragmas.
9. **HA add-on cleanup** — `run.sh` secret-echo gate; Dockerfile `alpine:3.22`; DOCS rotation note.
10. **Tests** — APNs status-code table; Frigate timeout/cap; rate-limit; round-trip iOS↔Go payload fixture.
11. **Verify + docs** — `make test`, `make notifier-test`, update `current-state.md` + `roadmap.md`.

## Acceptance criteria

- `make generate && make test` green (iOS 61+ tests).
- `make notifier-test` green; `go vet` clean.
- New entitlement file layout regenerates cleanly from `xcodegen`.
- `aps-environment` = `development` in Debug builds, `production` in Release/TestFlight builds (verify via `codesign -d --entitlements - <archived app>`).
- `/snapshot` returns 404 without a valid nonce or with an expired one.
- `/devices` returns 429 after 10 req/min/IP; 413 on oversized body.
- HA add-on logs the registration secret only once on generation.
- No `log.Printf` remaining in `notifier/` outside `_test.go`.
- `context.Context` accepted by every package that does network or DB I/O.

## Non-goals / explicit deferrals

- App Store submission.
- Multi-tenant support.
- Web dashboard for the notifier.
- iCloud sync for app settings.
- Per-screen UX work (Phase 2).

## Verification path

After all commits:

1. `make generate && make test && make notifier-test` locally — all green.
2. `make notifier-image` builds.
3. User installs the updated add-on in HA; verifies it starts cleanly and the secret is not re-logged.
4. User exports `DEVELOPMENT_TEAM=K7CBQW6MPG`, runs `make generate`, archives in Xcode, uploads to TestFlight; on the phone, registers + receives a real Frigate-triggered push with snapshot.
5. If verified: tag v0.2; update `current-state.md`.

## Rollback

Each commit is independent enough that any single one can be reverted without breaking the others, except: the entitlement split (commit 1) is the path-of-no-return for TestFlight pushes — reverting it would re-break Release builds. The notifier refactor (commit 7) touches every file but can be reverted as a unit.
