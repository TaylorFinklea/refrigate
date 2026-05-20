# Phase 2A — Notifier Service Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the `notifier/` Go service — it subscribes to Frigate's `frigate/reviews` MQTT topic, filters to alert-onset events, fetches and re-serves the detection snapshot, and sends an APNs push to every registered device.

**Architecture:** A single-binary Go service. Pure-logic packages (`review`, `config`, `snapshot`) are unit-tested in isolation; `store` uses pure-Go SQLite; `frigate`/`apns` wrap HTTP clients; `notify` is the dispatcher wiring them together behind interfaces; `httpapi` serves `/devices` + `/snapshot`; `mqtt` is a thin paho wrapper. `main.go` loads config and wires everything.

**Tech Stack:** Go 1.23+ · `eclipse/paho.mqtt.golang` (MQTT) · `sideshow/apns2` (APNs token auth) · `modernc.org/sqlite` (pure-Go SQLite, no cgo — keeps the Docker image static) · stdlib `net/http` · Go's stdlib `testing`.

---

## Conventions Used in Every Task

- **TDD** for all packages with logic. Write the failing test, watch it fail, implement, watch it pass, commit.
- **Working directory:** `/Users/tfinklea/git/refrigate/`. The notifier lives in `notifier/`.
- **Test command:** `cd notifier && go test ./...`
- **Build command:** `cd notifier && go build ./...`
- **Branch:** create and work on `phase-2a` off `main` (`git checkout -b phase-2a`).
- **Module path:** `refrigate-notifier` (private module, never `go get`'d). Internal imports look like `refrigate-notifier/internal/review`.
- **Commit footer:** every commit ends with `Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>`.
- This plan touches **only** `notifier/` — no iOS code changes.

---

## File Structure

```
notifier/
├── go.mod
├── go.sum
├── Dockerfile
├── README.md
├── cmd/refrigate-notifier/
│   └── main.go                     # config load + component wiring + run
└── internal/
    ├── config/config.go            # env-var config + validation
    ├── review/review.go            # ReviewMessage types, decode, IsAlertOnset, Deduper
    ├── store/store.go              # SQLite device-token store
    ├── snapshot/cache.go           # in-memory snapshot cache (jpeg + nonce + TTL)
    ├── frigate/client.go           # authenticated Frigate client (snapshot fetch)
    ├── apns/payload.go             # APNs JSON payload builder
    ├── apns/client.go              # APNs HTTP/2 sender (token auth)
    ├── notify/dispatcher.go        # review alert → snapshot → payload → fan-out
    ├── httpapi/server.go           # POST/DELETE /devices, GET /snapshot, GET /healthz
    └── mqtt/subscriber.go          # paho MQTT subscribe wrapper
```

Repo-root `Makefile` gains `notifier-test` and `notifier-build` targets in Task 1.

---

## Task 1: Go toolchain + module scaffold

**Files:**
- Create: `notifier/go.mod`
- Create: `notifier/internal/review/review.go` (placeholder so the module has a package)
- Create: `notifier/internal/review/review_test.go` (smoke test)
- Modify: `Makefile`
- Modify: `.gitignore`

- [ ] **Step 1: Create the `phase-2a` branch**

Run:
```bash
git checkout -b phase-2a
```

- [ ] **Step 2: Install Go if missing**

Run:
```bash
go version || brew install go
```
Expected: prints `go version go1.23...` or later, installing if needed.

- [ ] **Step 3: Initialize the Go module**

Run:
```bash
mkdir -p notifier/internal/review notifier/cmd/refrigate-notifier
cd notifier && go mod init refrigate-notifier
```
Expected: creates `notifier/go.mod` with `module refrigate-notifier`.

- [ ] **Step 4: Write a smoke test**

Create `notifier/internal/review/review.go`:

```go
// Package review models Frigate's frigate/reviews MQTT messages and the
// logic deciding when a review item warrants a push notification.
package review

// Version is a placeholder so the package compiles before Task 2 fills it in.
const Version = "0.1.0"
```

Create `notifier/internal/review/review_test.go`:

```go
package review

import "testing"

func TestSmoke(t *testing.T) {
	if Version == "" {
		t.Fatal("Version should be set")
	}
}
```

- [ ] **Step 5: Run the smoke test**

Run:
```bash
cd notifier && go test ./...
```
Expected: `ok  refrigate-notifier/internal/review`.

- [ ] **Step 6: Add Makefile targets**

Append to the repo-root `Makefile`:

```makefile
.PHONY: notifier-test notifier-build

notifier-test:
	cd notifier && go test ./...

notifier-build:
	cd notifier && go build ./...
```

- [ ] **Step 7: Update `.gitignore`**

Append to `.gitignore`:

```
# Go (notifier service)
notifier/refrigate-notifier
notifier/bin/
*.test
```

- [ ] **Step 8: Commit**

```bash
git add notifier/ Makefile .gitignore
git commit -m "$(cat <<'EOF'
chore: scaffold the Go notifier module

go mod init refrigate-notifier, a placeholder review package with a
smoke test, and Makefile targets (notifier-test / notifier-build).
Pure-Go module — no cgo — so the eventual Docker image stays static.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 2: `review` package — message decode, alert-onset, dedup

**Files:**
- Modify: `notifier/internal/review/review.go`
- Modify: `notifier/internal/review/review_test.go`

- [ ] **Step 1: Write the failing tests**

Replace `notifier/internal/review/review_test.go`:

```go
package review

import (
	"testing"
	"time"
)

const newAlertJSON = `{
  "type": "new",
  "before": null,
  "after": {
    "id": "1779270687.850353-nqcwdb",
    "camera": "front_door",
    "start_time": 1779270687.85,
    "end_time": null,
    "severity": "alert",
    "data": { "detections": ["1779270687.111-aaa"], "objects": ["person"], "zones": ["driveway"] }
  }
}`

const newDetectionJSON = `{
  "type": "new",
  "after": {
    "id": "d1", "camera": "backyard", "severity": "detection",
    "data": { "detections": ["e1"], "objects": ["dog"], "zones": [] }
  }
}`

const upgradeJSON = `{
  "type": "update",
  "before": { "id": "u1", "camera": "deck", "severity": "detection", "data": {} },
  "after":  { "id": "u1", "camera": "deck", "severity": "alert",
              "data": { "detections": ["e9"], "objects": ["person"], "zones": [] } }
}`

func TestDecodeNewAlert(t *testing.T) {
	msg, err := Decode([]byte(newAlertJSON))
	if err != nil {
		t.Fatalf("decode: %v", err)
	}
	if msg.Type != "new" || msg.After == nil {
		t.Fatalf("unexpected message: %+v", msg)
	}
	if msg.After.ID != "1779270687.850353-nqcwdb" || msg.After.Camera != "front_door" {
		t.Errorf("wrong id/camera: %+v", msg.After)
	}
	if msg.After.Severity != "alert" {
		t.Errorf("severity = %q", msg.After.Severity)
	}
	if len(msg.After.Data.Objects) != 1 || msg.After.Data.Objects[0] != "person" {
		t.Errorf("objects = %v", msg.After.Data.Objects)
	}
	if len(msg.After.Data.Detections) != 1 || msg.After.Data.Detections[0] != "1779270687.111-aaa" {
		t.Errorf("detections = %v", msg.After.Data.Detections)
	}
}

func TestIsAlertOnset(t *testing.T) {
	cases := []struct {
		name string
		json string
		want bool
	}{
		{"new alert", newAlertJSON, true},
		{"new detection", newDetectionJSON, false},
		{"detection upgraded to alert", upgradeJSON, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			msg, err := Decode([]byte(c.json))
			if err != nil {
				t.Fatalf("decode: %v", err)
			}
			if got := msg.IsAlertOnset(); got != c.want {
				t.Errorf("IsAlertOnset() = %v, want %v", got, c.want)
			}
		})
	}
}

func TestUpdateStayingAlertIsNotOnset(t *testing.T) {
	// An update where it was already an alert must not re-trigger.
	const stillAlert = `{"type":"update",
	  "before":{"id":"x","severity":"alert","data":{}},
	  "after":{"id":"x","severity":"alert","data":{}}}`
	msg, err := Decode([]byte(stillAlert))
	if err != nil {
		t.Fatalf("decode: %v", err)
	}
	if msg.IsAlertOnset() {
		t.Error("an already-alert update should not be an onset")
	}
}

func TestDeduperSuppressesRepeats(t *testing.T) {
	d := NewDeduper(time.Hour)
	now := time.Unix(1_000_000, 0)
	if !d.ShouldNotify("review-1", now) {
		t.Fatal("first sighting should notify")
	}
	if d.ShouldNotify("review-1", now.Add(time.Minute)) {
		t.Error("repeat within TTL should be suppressed")
	}
	if !d.ShouldNotify("review-1", now.Add(2*time.Hour)) {
		t.Error("after TTL the id should notify again")
	}
	if !d.ShouldNotify("review-2", now) {
		t.Error("a different id should notify")
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/review/`
Expected: FAIL — `Decode`, `IsAlertOnset`, `NewDeduper` undefined.

- [ ] **Step 3: Implement `review.go`**

Replace `notifier/internal/review/review.go`:

```go
// Package review models Frigate's frigate/reviews MQTT messages and the
// logic deciding when a review item warrants a push notification.
package review

import (
	"encoding/json"
	"sync"
	"time"
)

// Message is one frigate/reviews MQTT payload.
type Message struct {
	Type   string `json:"type"` // "new", "update", "end"
	Before *Item  `json:"before"`
	After  *Item  `json:"after"`
}

// Item is a review segment's state.
type Item struct {
	ID        string   `json:"id"`
	Camera    string   `json:"camera"`
	StartTime float64  `json:"start_time"`
	EndTime   *float64 `json:"end_time"`
	Severity  string   `json:"severity"` // "alert" or "detection"
	Data      Data     `json:"data"`
}

// Data is the review item's detection metadata.
type Data struct {
	Detections []string `json:"detections"`
	Objects    []string `json:"objects"`
	Zones      []string `json:"zones"`
}

// Decode parses a frigate/reviews MQTT payload.
func Decode(raw []byte) (Message, error) {
	var m Message
	err := json.Unmarshal(raw, &m)
	return m, err
}

// IsAlertOnset reports whether this message represents a review item
// *becoming* an alert: a brand-new alert, or a detection upgraded to one.
// An update where it was already an alert is not an onset.
func (m Message) IsAlertOnset() bool {
	if m.After == nil || m.After.Severity != "alert" {
		return false
	}
	switch m.Type {
	case "new":
		return true
	case "update":
		return m.Before == nil || m.Before.Severity != "alert"
	default:
		return false
	}
}

// Deduper suppresses repeat notifications for the same review id within a TTL.
type Deduper struct {
	mu   sync.Mutex
	seen map[string]time.Time
	ttl  time.Duration
}

// NewDeduper returns a Deduper that suppresses a review id for ttl.
func NewDeduper(ttl time.Duration) *Deduper {
	return &Deduper{seen: map[string]time.Time{}, ttl: ttl}
}

// ShouldNotify records the id and reports whether it should notify now —
// true unless the same id was seen within the TTL. Expired entries are
// pruned opportunistically.
func (d *Deduper) ShouldNotify(reviewID string, now time.Time) bool {
	d.mu.Lock()
	defer d.mu.Unlock()
	for id, t := range d.seen {
		if now.Sub(t) > d.ttl {
			delete(d.seen, id)
		}
	}
	if last, ok := d.seen[reviewID]; ok && now.Sub(last) <= d.ttl {
		return false
	}
	d.seen[reviewID] = now
	return true
}
```

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/review/`
Expected: PASS — all `review` tests.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/review/
git commit -m "$(cat <<'EOF'
feat(notifier): add review message decoding, alert-onset, dedup

Decode parses frigate/reviews payloads. IsAlertOnset is true only when
a review item *becomes* an alert (new alert, or detection upgraded) —
not for updates that were already alerts. Deduper suppresses repeat
pushes for the same review id within a TTL.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 3: `config` package — env-var configuration

**Files:**
- Create: `notifier/internal/config/config.go`
- Create: `notifier/internal/config/config_test.go`

- [ ] **Step 1: Write the failing tests**

Create `notifier/internal/config/config_test.go`:

```go
package config

import "testing"

func setEnv(t *testing.T, kv map[string]string) {
	t.Helper()
	for k, v := range kv {
		t.Setenv(k, v)
	}
}

func requiredEnv() map[string]string {
	return map[string]string{
		"MQTT_BROKER":         "tcp://mosquitto:1883",
		"FRIGATE_URL":         "http://frigate:5000",
		"APNS_KEY_PATH":       "/keys/AuthKey.p8",
		"APNS_KEY_ID":         "ABC123",
		"APNS_TEAM_ID":        "TEAM456",
		"APNS_TOPIC":          "app.refrigate.Refrigate",
		"APNS_ENVIRONMENT":    "sandbox",
		"REGISTRATION_SECRET": "s3cret",
		"PUBLIC_URL":          "https://frig.example.com/notifier",
	}
}

func TestLoadAppliesDefaults(t *testing.T) {
	setEnv(t, requiredEnv())
	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	if cfg.MQTTTopic != "frigate/reviews" {
		t.Errorf("MQTTTopic default = %q", cfg.MQTTTopic)
	}
	if cfg.ListenAddr != ":8080" {
		t.Errorf("ListenAddr default = %q", cfg.ListenAddr)
	}
	if cfg.DBPath != "/data/notifier.db" {
		t.Errorf("DBPath default = %q", cfg.DBPath)
	}
}

func TestLoadFailsOnMissingRequired(t *testing.T) {
	env := requiredEnv()
	delete(env, "APNS_KEY_ID")
	setEnv(t, env)
	if _, err := Load(); err == nil {
		t.Fatal("Load should fail when APNS_KEY_ID is missing")
	}
}

func TestLoadRejectsBadEnvironment(t *testing.T) {
	env := requiredEnv()
	env["APNS_ENVIRONMENT"] = "staging"
	setEnv(t, env)
	if _, err := Load(); err == nil {
		t.Fatal("Load should reject APNS_ENVIRONMENT=staging")
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/config/`
Expected: FAIL — `Load` undefined.

- [ ] **Step 3: Implement `config.go`**

Create `notifier/internal/config/config.go`:

```go
// Package config loads the notifier's settings from environment variables.
package config

import (
	"fmt"
	"os"
)

// Config holds every notifier setting.
type Config struct {
	MQTTBroker   string
	MQTTUsername string
	MQTTPassword string
	MQTTTopic    string

	FrigateURL      string
	FrigateUsername string
	FrigatePassword string

	APNSKeyPath     string
	APNSKeyID       string
	APNSTeamID      string
	APNSTopic       string
	APNSEnvironment string // "sandbox" or "production"

	RegistrationSecret string
	PublicURL          string
	ListenAddr         string
	DBPath             string
}

// Load reads the configuration from the environment, applies defaults, and
// validates required fields.
func Load() (Config, error) {
	c := Config{
		MQTTBroker:         os.Getenv("MQTT_BROKER"),
		MQTTUsername:       os.Getenv("MQTT_USERNAME"),
		MQTTPassword:       os.Getenv("MQTT_PASSWORD"),
		MQTTTopic:          envOr("MQTT_TOPIC", "frigate/reviews"),
		FrigateURL:         os.Getenv("FRIGATE_URL"),
		FrigateUsername:    os.Getenv("FRIGATE_USERNAME"),
		FrigatePassword:    os.Getenv("FRIGATE_PASSWORD"),
		APNSKeyPath:        os.Getenv("APNS_KEY_PATH"),
		APNSKeyID:          os.Getenv("APNS_KEY_ID"),
		APNSTeamID:         os.Getenv("APNS_TEAM_ID"),
		APNSTopic:          os.Getenv("APNS_TOPIC"),
		APNSEnvironment:    os.Getenv("APNS_ENVIRONMENT"),
		RegistrationSecret: os.Getenv("REGISTRATION_SECRET"),
		PublicURL:          os.Getenv("PUBLIC_URL"),
		ListenAddr:         envOr("LISTEN_ADDR", ":8080"),
		DBPath:             envOr("DB_PATH", "/data/notifier.db"),
	}

	required := map[string]string{
		"MQTT_BROKER":         c.MQTTBroker,
		"FRIGATE_URL":         c.FrigateURL,
		"APNS_KEY_PATH":       c.APNSKeyPath,
		"APNS_KEY_ID":         c.APNSKeyID,
		"APNS_TEAM_ID":        c.APNSTeamID,
		"APNS_TOPIC":          c.APNSTopic,
		"APNS_ENVIRONMENT":    c.APNSEnvironment,
		"REGISTRATION_SECRET": c.RegistrationSecret,
		"PUBLIC_URL":          c.PublicURL,
	}
	for name, value := range required {
		if value == "" {
			return Config{}, fmt.Errorf("required env var %s is not set", name)
		}
	}
	if c.APNSEnvironment != "sandbox" && c.APNSEnvironment != "production" {
		return Config{}, fmt.Errorf("APNS_ENVIRONMENT must be 'sandbox' or 'production', got %q", c.APNSEnvironment)
	}
	return c, nil
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
```

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/config/`
Expected: PASS — 3 config tests.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/config/
git commit -m "$(cat <<'EOF'
feat(notifier): add env-var configuration loader

Config.Load reads every setting from the environment, applies defaults
for the optional ones (MQTT topic, listen addr, DB path), and fails
fast if a required var is missing or APNS_ENVIRONMENT isn't
sandbox/production.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 4: `store` package — SQLite device-token store

**Files:**
- Create: `notifier/internal/store/store.go`
- Create: `notifier/internal/store/store_test.go`

- [ ] **Step 1: Add the SQLite dependency**

Run:
```bash
cd notifier && go get modernc.org/sqlite
```
Expected: `go.mod`/`go.sum` updated with `modernc.org/sqlite`.

- [ ] **Step 2: Write the failing tests**

Create `notifier/internal/store/store_test.go`:

```go
package store

import (
	"path/filepath"
	"testing"
	"time"
)

func tempStore(t *testing.T) *Store {
	t.Helper()
	s, err := Open(filepath.Join(t.TempDir(), "test.db"))
	if err != nil {
		t.Fatalf("Open: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

func TestUpsertAndAll(t *testing.T) {
	s := tempStore(t)
	now := time.Unix(1_000_000, 0)
	if err := s.Upsert("tokenA", "sandbox", now); err != nil {
		t.Fatalf("Upsert: %v", err)
	}
	if err := s.Upsert("tokenB", "production", now); err != nil {
		t.Fatalf("Upsert: %v", err)
	}
	devices, err := s.All()
	if err != nil {
		t.Fatalf("All: %v", err)
	}
	if len(devices) != 2 {
		t.Fatalf("expected 2 devices, got %d", len(devices))
	}
}

func TestUpsertIsIdempotent(t *testing.T) {
	s := tempStore(t)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokenA", "sandbox", now)
	_ = s.Upsert("tokenA", "production", now.Add(time.Hour)) // same token, new env
	devices, _ := s.All()
	if len(devices) != 1 {
		t.Fatalf("re-upserting a token should not duplicate it: got %d", len(devices))
	}
	if devices[0].Environment != "production" {
		t.Errorf("environment should update on re-upsert: got %q", devices[0].Environment)
	}
}

func TestDelete(t *testing.T) {
	s := tempStore(t)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokenA", "sandbox", now)
	if err := s.Delete("tokenA"); err != nil {
		t.Fatalf("Delete: %v", err)
	}
	devices, _ := s.All()
	if len(devices) != 0 {
		t.Errorf("expected 0 devices after delete, got %d", len(devices))
	}
	// Deleting a missing token is not an error.
	if err := s.Delete("ghost"); err != nil {
		t.Errorf("deleting a missing token should be a no-op, got %v", err)
	}
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `cd notifier && go test ./internal/store/`
Expected: FAIL — `Open`, `Store` undefined.

- [ ] **Step 4: Implement `store.go`**

Create `notifier/internal/store/store.go`:

```go
// Package store persists APNs device tokens in SQLite.
package store

import (
	"database/sql"
	"time"

	_ "modernc.org/sqlite" // pure-Go SQLite driver, registered as "sqlite"
)

// Device is one registered APNs device token.
type Device struct {
	Token       string
	Environment string // "sandbox" or "production"
	CreatedAt   time.Time
	LastSeen    time.Time
}

// Store is a SQLite-backed device-token store.
type Store struct {
	db *sql.DB
}

// Open opens (creating if needed) the SQLite store at path and migrates it.
func Open(path string) (*Store, error) {
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return nil, err
	}
	if _, err := db.Exec(`
		CREATE TABLE IF NOT EXISTS devices (
			token       TEXT PRIMARY KEY,
			environment TEXT NOT NULL,
			created_at  INTEGER NOT NULL,
			last_seen   INTEGER NOT NULL
		)`); err != nil {
		db.Close()
		return nil, err
	}
	return &Store{db: db}, nil
}

// Close releases the database handle.
func (s *Store) Close() error { return s.db.Close() }

// Upsert inserts a device token, or updates the environment + last_seen of an
// existing one. created_at is preserved on update.
func (s *Store) Upsert(token, environment string, now time.Time) error {
	_, err := s.db.Exec(`
		INSERT INTO devices (token, environment, created_at, last_seen)
		VALUES (?, ?, ?, ?)
		ON CONFLICT(token) DO UPDATE SET
			environment = excluded.environment,
			last_seen   = excluded.last_seen`,
		token, environment, now.Unix(), now.Unix())
	return err
}

// Delete removes a device token. Removing a missing token is not an error.
func (s *Store) Delete(token string) error {
	_, err := s.db.Exec(`DELETE FROM devices WHERE token = ?`, token)
	return err
}

// All returns every registered device.
func (s *Store) All() ([]Device, error) {
	rows, err := s.db.Query(`SELECT token, environment, created_at, last_seen FROM devices`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var devices []Device
	for rows.Next() {
		var d Device
		var created, seen int64
		if err := rows.Scan(&d.Token, &d.Environment, &created, &seen); err != nil {
			return nil, err
		}
		d.CreatedAt = time.Unix(created, 0)
		d.LastSeen = time.Unix(seen, 0)
		devices = append(devices, d)
	}
	return devices, rows.Err()
}
```

- [ ] **Step 5: Run tests**

Run: `cd notifier && go test ./internal/store/`
Expected: PASS — 3 store tests.

- [ ] **Step 6: Commit**

```bash
git add notifier/internal/store/ notifier/go.mod notifier/go.sum
git commit -m "$(cat <<'EOF'
feat(notifier): add SQLite device-token store

Open/Upsert/Delete/All over a single devices table. Upsert is
idempotent on the token primary key (re-registering refreshes the
environment + last_seen, keeps created_at). Uses the pure-Go
modernc.org/sqlite driver so the binary stays cgo-free.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 5: `snapshot` package — in-memory snapshot cache

**Files:**
- Create: `notifier/internal/snapshot/cache.go`
- Create: `notifier/internal/snapshot/cache_test.go`

- [ ] **Step 1: Write the failing tests**

Create `notifier/internal/snapshot/cache_test.go`:

```go
package snapshot

import (
	"testing"
	"time"
)

func TestStoreAndGet(t *testing.T) {
	c := NewCache(10 * time.Minute)
	now := time.Unix(1_000_000, 0)
	nonce := c.Store("review-1", []byte("jpeg-bytes"), now)
	if nonce == "" {
		t.Fatal("Store should return a non-empty nonce")
	}
	data, ok := c.Get("review-1", nonce, now)
	if !ok {
		t.Fatal("Get with the right nonce should succeed")
	}
	if string(data) != "jpeg-bytes" {
		t.Errorf("got %q", data)
	}
}

func TestGetRejectsWrongNonce(t *testing.T) {
	c := NewCache(10 * time.Minute)
	now := time.Unix(1_000_000, 0)
	c.Store("review-1", []byte("x"), now)
	if _, ok := c.Get("review-1", "wrong-nonce", now); ok {
		t.Error("Get with a wrong nonce must fail")
	}
}

func TestGetRejectsExpired(t *testing.T) {
	c := NewCache(10 * time.Minute)
	now := time.Unix(1_000_000, 0)
	nonce := c.Store("review-1", []byte("x"), now)
	if _, ok := c.Get("review-1", nonce, now.Add(11*time.Minute)); ok {
		t.Error("Get after the TTL must fail")
	}
}

func TestNoncesAreUnique(t *testing.T) {
	c := NewCache(time.Minute)
	now := time.Unix(1_000_000, 0)
	a := c.Store("r1", []byte("x"), now)
	b := c.Store("r2", []byte("y"), now)
	if a == b {
		t.Error("each Store call should mint a distinct nonce")
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/snapshot/`
Expected: FAIL — `NewCache` undefined.

- [ ] **Step 3: Implement `cache.go`**

Create `notifier/internal/snapshot/cache.go`:

```go
// Package snapshot holds alert snapshot JPEGs in memory so the notifier can
// re-serve them to the iOS Notification Service Extension without exposing
// Frigate's authenticated API.
package snapshot

import (
	"crypto/rand"
	"encoding/hex"
	"sync"
	"time"
)

type entry struct {
	data    []byte
	nonce   string
	storedAt time.Time
}

// Cache maps a review id to its snapshot JPEG, guarded by a per-entry nonce
// and a TTL.
type Cache struct {
	mu  sync.Mutex
	ttl time.Duration
	m   map[string]entry
}

// NewCache returns a Cache whose entries expire after ttl.
func NewCache(ttl time.Duration) *Cache {
	return &Cache{ttl: ttl, m: map[string]entry{}}
}

// Store caches data for reviewID and returns a fresh nonce that Get requires.
func (c *Cache) Store(reviewID string, data []byte, now time.Time) string {
	nonce := newNonce()
	c.mu.Lock()
	defer c.mu.Unlock()
	c.pruneLocked(now)
	c.m[reviewID] = entry{data: data, nonce: nonce, storedAt: now}
	return nonce
}

// Get returns the cached JPEG when the nonce matches and the entry is unexpired.
func (c *Cache) Get(reviewID, nonce string, now time.Time) ([]byte, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	e, ok := c.m[reviewID]
	if !ok || e.nonce != nonce || now.Sub(e.storedAt) > c.ttl {
		return nil, false
	}
	return e.data, true
}

func (c *Cache) pruneLocked(now time.Time) {
	for id, e := range c.m {
		if now.Sub(e.storedAt) > c.ttl {
			delete(c.m, id)
		}
	}
}

func newNonce() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}
```

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/snapshot/`
Expected: PASS — 4 snapshot tests.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/snapshot/
git commit -m "$(cat <<'EOF'
feat(notifier): add in-memory snapshot cache with nonce + TTL

The notifier fetches an alert snapshot from Frigate once and caches it
keyed by review id. Each entry carries a random nonce; Get requires the
matching nonce and rejects expired entries. This lets the iOS extension
fetch the image from the notifier with an unguessable URL and no
Frigate credentials.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 6: `apns` package — payload builder

**Files:**
- Create: `notifier/internal/apns/payload.go`
- Create: `notifier/internal/apns/payload_test.go`

- [ ] **Step 1: Write the failing tests**

Create `notifier/internal/apns/payload_test.go`:

```go
package apns

import (
	"encoding/json"
	"testing"
)

func TestBuildPayloadFull(t *testing.T) {
	raw := BuildPayload(Notification{
		Title:    "Person — Front Door",
		Body:     "person in driveway",
		ReviewID: "r1",
		Camera:   "front_door",
		EventID:  "e1",
		ImageURL: "https://n/snapshot/r1?t=abc",
	})

	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("payload is not valid JSON: %v", err)
	}
	aps := got["aps"].(map[string]any)
	alert := aps["alert"].(map[string]any)
	if alert["title"] != "Person — Front Door" || alert["body"] != "person in driveway" {
		t.Errorf("alert = %v", alert)
	}
	if aps["mutable-content"].(float64) != 1 {
		t.Errorf("mutable-content = %v", aps["mutable-content"])
	}
	if aps["category"] != "FRIGATE_ALERT" {
		t.Errorf("category = %v", aps["category"])
	}
	ref := got["refrigate"].(map[string]any)
	if ref["reviewId"] != "r1" || ref["camera"] != "front_door" || ref["eventId"] != "e1" {
		t.Errorf("refrigate = %v", ref)
	}
	if ref["imageURL"] != "https://n/snapshot/r1?t=abc" {
		t.Errorf("imageURL = %v", ref["imageURL"])
	}
}

func TestBuildPayloadOmitsEmptyImageURL(t *testing.T) {
	raw := BuildPayload(Notification{
		Title: "Person — Backyard", Body: "person", ReviewID: "r2", Camera: "backyard", EventID: "e2",
	})
	var got map[string]any
	_ = json.Unmarshal(raw, &got)
	ref := got["refrigate"].(map[string]any)
	if _, present := ref["imageURL"]; present {
		t.Error("imageURL should be omitted when empty")
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/apns/`
Expected: FAIL — `BuildPayload`, `Notification` undefined.

- [ ] **Step 3: Implement `payload.go`**

Create `notifier/internal/apns/payload.go`:

```go
// Package apns builds APNs notification payloads and sends them to Apple.
package apns

import "encoding/json"

// Notification is the notifier's view of one push, before APNs encoding.
type Notification struct {
	Title    string
	Body     string
	ReviewID string
	Camera   string
	EventID  string
	ImageURL string // empty when no snapshot is available
}

// BuildPayload encodes a Notification into the APNs JSON payload defined by
// the Phase 2 spec's contract.
func BuildPayload(n Notification) []byte {
	refrigate := map[string]string{
		"reviewId": n.ReviewID,
		"camera":   n.Camera,
		"eventId":  n.EventID,
	}
	if n.ImageURL != "" {
		refrigate["imageURL"] = n.ImageURL
	}
	payload := map[string]any{
		"aps": map[string]any{
			"alert": map[string]string{
				"title": n.Title,
				"body":  n.Body,
			},
			"sound":           "default",
			"mutable-content": 1,
			"category":        "FRIGATE_ALERT",
		},
		"refrigate": refrigate,
	}
	raw, _ := json.Marshal(payload)
	return raw
}
```

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/apns/`
Expected: PASS — 2 payload tests.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/apns/
git commit -m "$(cat <<'EOF'
feat(notifier): add APNs payload builder

BuildPayload encodes a Notification into the spec's APNs JSON: aps
with the alert title/body, mutable-content for the service extension,
the FRIGATE_ALERT category, and a refrigate object with reviewId /
camera / eventId / optional imageURL.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 7: `apns` package — APNs HTTP/2 sender

**Files:**
- Create: `notifier/internal/apns/client.go`

- [ ] **Step 1: Add the APNs dependency**

Run:
```bash
cd notifier && go get github.com/sideshow/apns2
```
Expected: `go.mod`/`go.sum` updated.

- [ ] **Step 2: Implement `client.go`**

The APNs client wraps `sideshow/apns2`. It's a thin integration layer — exercised by the manual sandbox test in Task 12's verification, not a unit test (a unit test would only test the mock).

Create `notifier/internal/apns/client.go`:

```go
package apns

import (
	"fmt"

	"github.com/sideshow/apns2"
	"github.com/sideshow/apns2/token"
)

// Client sends push payloads to Apple. One Client serves both APNs
// environments — each Send is routed by the device's own environment.
type Client struct {
	topic      string
	sandbox    *apns2.Client
	production *apns2.Client
}

// NewClient builds an APNs token-auth client from a .p8 key.
func NewClient(keyPath, keyID, teamID, topic string) (*Client, error) {
	authKey, err := token.AuthKeyFromFile(keyPath)
	if err != nil {
		return nil, fmt.Errorf("load APNs key: %w", err)
	}
	tok := &token.Token{AuthKey: authKey, KeyID: keyID, TeamID: teamID}
	return &Client{
		topic:      topic,
		sandbox:    apns2.NewTokenClient(tok).Development(),
		production: apns2.NewTokenClient(tok).Production(),
	}, nil
}

// Send pushes payload to one device token on the given environment
// ("sandbox" or "production"). It returns the APNs HTTP status code.
func (c *Client) Send(deviceToken, environment string, payload []byte) (int, error) {
	client := c.production
	if environment == "sandbox" {
		client = c.sandbox
	}
	res, err := client.Push(&apns2.Notification{
		DeviceToken: deviceToken,
		Topic:       c.topic,
		Payload:     payload,
	})
	if err != nil {
		return 0, err
	}
	return res.StatusCode, nil
}
```

- [ ] **Step 3: Build to verify it compiles**

Run: `cd notifier && go build ./...`
Expected: builds clean.

- [ ] **Step 4: Commit**

```bash
git add notifier/internal/apns/client.go notifier/go.mod notifier/go.sum
git commit -m "$(cat <<'EOF'
feat(notifier): add APNs HTTP/2 sender with token auth

Client wraps sideshow/apns2 with a .p8 token-auth credential and holds
both a sandbox and a production apns2 client; Send routes each push to
the environment the device registered with and returns the APNs HTTP
status so the dispatcher can prune 410-Unregistered tokens.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 8: `frigate` package — authenticated snapshot client

**Files:**
- Create: `notifier/internal/frigate/client.go`
- Create: `notifier/internal/frigate/client_test.go`

- [ ] **Step 1: Write the failing tests**

Create `notifier/internal/frigate/client_test.go`:

```go
package frigate

import (
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
)

func TestSnapshotLogsInThenFetches(t *testing.T) {
	var loginHits, snapHits int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/login":
			atomic.AddInt32(&loginHits, 1)
			http.SetCookie(w, &http.Cookie{Name: "frigate_token", Value: "tok"})
			w.WriteHeader(http.StatusOK)
		case "/api/events/e1/snapshot.jpg":
			if _, err := r.Cookie("frigate_token"); err != nil {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			atomic.AddInt32(&snapHits, 1)
			_, _ = w.Write([]byte("JPEGDATA"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	c := NewClient(srv.URL, "user", "pass")
	data, err := c.Snapshot("e1")
	if err != nil {
		t.Fatalf("Snapshot: %v", err)
	}
	if string(data) != "JPEGDATA" {
		t.Errorf("got %q", data)
	}
	if loginHits != 1 || snapHits != 1 {
		t.Errorf("loginHits=%d snapHits=%d", loginHits, snapHits)
	}

	// Second call reuses the cookie — no second login.
	if _, err := c.Snapshot("e1"); err != nil {
		t.Fatalf("second Snapshot: %v", err)
	}
	if loginHits != 1 {
		t.Errorf("expected the cookie to be reused, loginHits=%d", loginHits)
	}
}

func TestSnapshotRetriesOn401(t *testing.T) {
	var serverHasToken atomic.Bool // false until login; flips false again once to force a relogin
	var logins int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/login":
			atomic.AddInt32(&logins, 1)
			serverHasToken.Store(true)
			http.SetCookie(w, &http.Cookie{Name: "frigate_token", Value: "tok"})
			w.WriteHeader(http.StatusOK)
		case "/api/events/e1/snapshot.jpg":
			if !serverHasToken.Load() {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			// Expire the session right after serving once, so the *next*
			// snapshot attempt 401s and forces a relogin.
			serverHasToken.Store(false)
			_, _ = w.Write([]byte("JPEGDATA"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	c := NewClient(srv.URL, "user", "pass")
	if _, err := c.Snapshot("e1"); err != nil { // login + fetch
		t.Fatalf("first: %v", err)
	}
	if _, err := c.Snapshot("e1"); err != nil { // 401 -> relogin -> fetch
		t.Fatalf("second: %v", err)
	}
	if logins != 2 {
		t.Errorf("expected 2 logins (initial + relogin), got %d", logins)
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/frigate/`
Expected: FAIL — `NewClient` undefined.

- [ ] **Step 3: Implement `client.go`**

Create `notifier/internal/frigate/client.go`:

```go
// Package frigate is a minimal authenticated client for fetching event
// snapshots from a Frigate server.
package frigate

import (
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"strings"
	"sync"
)

// Client fetches snapshots from Frigate, holding a JWT session cookie and
// re-logging-in when the cookie expires.
type Client struct {
	baseURL  string
	username string
	password string

	mu         sync.Mutex
	http       *http.Client
	loggedIn   bool
}

// NewClient builds a Frigate client. Empty username/password means the
// configured URL needs no authentication.
func NewClient(baseURL, username, password string) *Client {
	jar, _ := cookiejar.New(nil)
	return &Client{
		baseURL:  strings.TrimRight(baseURL, "/"),
		username: username,
		password: password,
		http:     &http.Client{Jar: jar},
	}
}

// Snapshot fetches /api/events/<id>/snapshot.jpg. It logs in on demand and
// retries once if the session has expired (HTTP 401/403).
func (c *Client) Snapshot(eventID string) ([]byte, error) {
	data, status, err := c.fetchSnapshot(eventID)
	if err != nil {
		return nil, err
	}
	if status == http.StatusUnauthorized || status == http.StatusForbidden {
		if err := c.login(); err != nil {
			return nil, err
		}
		data, status, err = c.fetchSnapshot(eventID)
		if err != nil {
			return nil, err
		}
	}
	if status != http.StatusOK {
		return nil, fmt.Errorf("snapshot %s: HTTP %d", eventID, status)
	}
	return data, nil
}

func (c *Client) fetchSnapshot(eventID string) ([]byte, int, error) {
	c.mu.Lock()
	needLogin := !c.loggedIn && c.username != ""
	c.mu.Unlock()
	if needLogin {
		if err := c.login(); err != nil {
			return nil, 0, err
		}
	}

	url := fmt.Sprintf("%s/api/events/%s/snapshot.jpg", c.baseURL, eventID)
	resp, err := c.http.Get(url)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, resp.StatusCode, err
	}
	return body, resp.StatusCode, nil
}

func (c *Client) login() error {
	if c.username == "" {
		return nil
	}
	body := strings.NewReader(fmt.Sprintf(
		`{"user":%q,"password":%q}`, c.username, c.password))
	resp, err := c.http.Post(c.baseURL+"/api/login", "application/json", body)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("frigate login: HTTP %d", resp.StatusCode)
	}
	c.mu.Lock()
	c.loggedIn = true
	c.mu.Unlock()
	return nil
}
```

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/frigate/`
Expected: PASS — `TestSnapshotLogsInThenFetches`, `TestSnapshotRetriesOn401`.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/frigate/
git commit -m "$(cat <<'EOF'
feat(notifier): add authenticated Frigate snapshot client

Client.Snapshot fetches /api/events/<id>/snapshot.jpg, logging in on
demand to obtain the frigate_token cookie and retrying once when the
session expires (401/403) — the server-side mirror of the iOS app's
ReloginInterceptor. Empty credentials skip auth entirely.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 9: `notify` package — the dispatcher

**Files:**
- Create: `notifier/internal/notify/dispatcher.go`
- Create: `notifier/internal/notify/dispatcher_test.go`

- [ ] **Step 1: Write the failing tests**

Create `notifier/internal/notify/dispatcher_test.go`:

```go
package notify

import (
	"encoding/json"
	"errors"
	"testing"
	"time"

	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

type fakeFrigate struct {
	data []byte
	err  error
}

func (f fakeFrigate) Snapshot(string) ([]byte, error) { return f.data, f.err }

type sentPush struct {
	token, environment string
	payload            []byte
}

type fakePusher struct {
	sent    []sentPush
	statuses map[string]int // token -> status to return
}

func (p *fakePusher) Send(token, environment string, payload []byte) (int, error) {
	p.sent = append(p.sent, sentPush{token, environment, payload})
	if s, ok := p.statuses[token]; ok {
		return s, nil
	}
	return 200, nil
}

func newAlert(reviewID string) review.Message {
	return review.Message{
		Type: "new",
		After: &review.Item{
			ID: reviewID, Camera: "front_door", Severity: "alert",
			Data: review.Data{
				Detections: []string{"e1"},
				Objects:    []string{"person"},
				Zones:      []string{"driveway"},
			},
		},
	}
}

func newDispatcher(t *testing.T, frig fakeFrigate, pusher *fakePusher) (*Dispatcher, *store.Store) {
	t.Helper()
	s, err := store.Open(t.TempDir() + "/d.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	d := New(frig, pusher, s, snapshot.NewCache(time.Minute),
		"https://n", review.NewDeduper(time.Hour))
	return d, s
}

func TestHandleSendsToAllDevices(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)
	_ = s.Upsert("tokB", "production", now)

	d.Handle(newAlert("r1"), now)

	if len(pusher.sent) != 2 {
		t.Fatalf("expected 2 pushes, got %d", len(pusher.sent))
	}
	var payload map[string]any
	_ = json.Unmarshal(pusher.sent[0].payload, &payload)
	ref := payload["refrigate"].(map[string]any)
	if ref["camera"] != "front_door" || ref["eventId"] != "e1" {
		t.Errorf("payload refrigate = %v", ref)
	}
	if _, hasImage := ref["imageURL"]; !hasImage {
		t.Error("a successful snapshot fetch should populate imageURL")
	}
}

func TestHandleIgnoresNonAlerts(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	_ = s.Upsert("tokA", "sandbox", time.Unix(1_000_000, 0))

	detection := review.Message{Type: "new", After: &review.Item{ID: "d1", Severity: "detection"}}
	d.Handle(detection, time.Unix(1_000_000, 0))

	if len(pusher.sent) != 0 {
		t.Errorf("a detection must not push, got %d", len(pusher.sent))
	}
}

func TestHandleDedupes(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(newAlert("r1"), now)
	d.Handle(newAlert("r1"), now.Add(time.Minute)) // same review id

	if len(pusher.sent) != 1 {
		t.Errorf("the same review id should push once, got %d", len(pusher.sent))
	}
}

func TestHandleStillPushesWhenSnapshotFails(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{err: errors.New("boom")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(newAlert("r1"), now)

	if len(pusher.sent) != 1 {
		t.Fatalf("a snapshot failure must not block the push, got %d", len(pusher.sent))
	}
	var payload map[string]any
	_ = json.Unmarshal(pusher.sent[0].payload, &payload)
	ref := payload["refrigate"].(map[string]any)
	if _, hasImage := ref["imageURL"]; hasImage {
		t.Error("imageURL must be omitted when the snapshot failed")
	}
}

func TestHandlePrunesUnregisteredTokens(t *testing.T) {
	pusher := &fakePusher{statuses: map[string]int{"dead": 410}}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("dead", "sandbox", now)
	_ = s.Upsert("live", "sandbox", now)

	d.Handle(newAlert("r1"), now)

	devices, _ := s.All()
	if len(devices) != 1 || devices[0].Token != "live" {
		t.Errorf("a 410 token should be pruned, remaining: %v", devices)
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/notify/`
Expected: FAIL — `New`, `Dispatcher` undefined.

- [ ] **Step 3: Implement `dispatcher.go`**

Create `notifier/internal/notify/dispatcher.go`:

```go
// Package notify turns a Frigate alert into APNs pushes to every device.
package notify

import (
	"fmt"
	"log/slog"
	"strings"
	"time"

	"refrigate-notifier/internal/apns"
	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

// SnapshotFetcher fetches an event snapshot JPEG from Frigate.
type SnapshotFetcher interface {
	Snapshot(eventID string) ([]byte, error)
}

// Pusher sends an APNs payload to one device token.
type Pusher interface {
	Send(deviceToken, environment string, payload []byte) (int, error)
}

// DeviceStore lists and prunes registered devices.
type DeviceStore interface {
	All() ([]store.Device, error)
	Delete(token string) error
}

// Dispatcher handles review messages: on an alert onset it fetches the
// snapshot, caches it, and pushes to every registered device.
type Dispatcher struct {
	frigate   SnapshotFetcher
	pusher    Pusher
	devices   DeviceStore
	snapshots *snapshot.Cache
	publicURL string
	deduper   *review.Deduper
}

// New wires a Dispatcher.
func New(frigate SnapshotFetcher, pusher Pusher, devices DeviceStore,
	snapshots *snapshot.Cache, publicURL string, deduper *review.Deduper) *Dispatcher {
	return &Dispatcher{
		frigate:   frigate,
		pusher:    pusher,
		devices:   devices,
		snapshots: snapshots,
		publicURL: strings.TrimRight(publicURL, "/"),
		deduper:   deduper,
	}
}

// Handle processes one decoded review message.
func (d *Dispatcher) Handle(msg review.Message, now time.Time) {
	if !msg.IsAlertOnset() {
		return
	}
	item := msg.After
	if !d.deduper.ShouldNotify(item.ID, now) {
		return
	}

	imageURL := d.cacheSnapshot(item, now)

	notif := apns.Notification{
		Title:    fmt.Sprintf("%s — %s", titleCase(firstOr(item.Data.Objects, "Motion")), prettyCamera(item.Camera)),
		Body:     body(item),
		ReviewID: item.ID,
		Camera:   item.Camera,
		EventID:  firstOr(item.Data.Detections, ""),
		ImageURL: imageURL,
	}
	payload := apns.BuildPayload(notif)

	devices, err := d.devices.All()
	if err != nil {
		slog.Error("notify: list devices", "err", err)
		return
	}
	for _, dev := range devices {
		status, err := d.pusher.Send(dev.Token, dev.Environment, payload)
		if err != nil {
			slog.Error("notify: push failed", "token", short(dev.Token), "err", err)
			continue
		}
		if status == 410 { // Unregistered — Apple says drop this token.
			if err := d.devices.Delete(dev.Token); err != nil {
				slog.Error("notify: prune token", "err", err)
			}
		}
	}
}

// cacheSnapshot fetches the first detection's snapshot, caches it, and returns
// the tokenized public URL — or "" when there's nothing to show.
func (d *Dispatcher) cacheSnapshot(item *review.Item, now time.Time) string {
	if len(item.Data.Detections) == 0 {
		return ""
	}
	data, err := d.frigate.Snapshot(item.Data.Detections[0])
	if err != nil {
		slog.Warn("notify: snapshot fetch failed", "review", item.ID, "err", err)
		return ""
	}
	nonce := d.snapshots.Store(item.ID, data, now)
	return fmt.Sprintf("%s/snapshot/%s?t=%s", d.publicURL, item.ID, nonce)
}

func body(item *review.Item) string {
	objects := strings.Join(item.Data.Objects, ", ")
	if objects == "" {
		objects = "motion"
	}
	if len(item.Data.Zones) > 0 {
		return fmt.Sprintf("%s in %s", objects, strings.Join(item.Data.Zones, ", "))
	}
	return objects
}

func firstOr(xs []string, fallback string) string {
	if len(xs) > 0 {
		return xs[0]
	}
	return fallback
}

func titleCase(s string) string {
	if s == "" {
		return s
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// prettyCamera mirrors the iOS app's Camera.displayName: underscores/hyphens
// to spaces, each word title-cased.
func prettyCamera(name string) string {
	words := strings.FieldsFunc(name, func(r rune) bool { return r == '_' || r == '-' })
	for i, w := range words {
		words[i] = titleCase(w)
	}
	return strings.Join(words, " ")
}

func short(token string) string {
	if len(token) <= 8 {
		return token
	}
	return token[:8] + "…"
}
```

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/notify/`
Expected: PASS — 5 dispatcher tests.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/notify/
git commit -m "$(cat <<'EOF'
feat(notifier): add the dispatcher (alert -> snapshot -> push fan-out)

Dispatcher.Handle ignores non-alert-onset messages, dedupes by review
id, fetches + caches the first detection's snapshot (degrading to a
text-only push if that fails), builds the payload, and pushes to every
registered device. APNs 410 responses prune the dead token from the
store. Camera names get the same prettifying the iOS app does.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 10: `httpapi` package — the HTTP server

**Files:**
- Create: `notifier/internal/httpapi/server.go`
- Create: `notifier/internal/httpapi/server_test.go`

- [ ] **Step 1: Write the failing tests**

Create `notifier/internal/httpapi/server_test.go`:

```go
package httpapi

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

func testServer(t *testing.T) (http.Handler, *store.Store, *snapshot.Cache) {
	t.Helper()
	s, err := store.Open(t.TempDir() + "/h.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	cache := snapshot.NewCache(time.Minute)
	return NewServer(s, cache, "s3cret"), s, cache
}

func TestRegisterDeviceRequiresSecret(t *testing.T) {
	h, _, _ := testServer(t)
	req := httptest.NewRequest(http.MethodPost, "/devices",
		strings.NewReader(`{"token":"abc","environment":"sandbox"}`))
	// no X-Registration-Secret header
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Errorf("expected 401 without the secret, got %d", rec.Code)
	}
}

func TestRegisterDeviceStoresToken(t *testing.T) {
	h, s, _ := testServer(t)
	req := httptest.NewRequest(http.MethodPost, "/devices",
		strings.NewReader(`{"token":"abc","environment":"sandbox"}`))
	req.Header.Set("X-Registration-Secret", "s3cret")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	devices, _ := s.All()
	if len(devices) != 1 || devices[0].Token != "abc" {
		t.Errorf("token not stored: %v", devices)
	}
}

func TestDeregisterDevice(t *testing.T) {
	h, s, _ := testServer(t)
	_ = s.Upsert("abc", "sandbox", time.Now())
	req := httptest.NewRequest(http.MethodDelete, "/devices/abc", nil)
	req.Header.Set("X-Registration-Secret", "s3cret")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	devices, _ := s.All()
	if len(devices) != 0 {
		t.Errorf("token not deleted: %v", devices)
	}
}

func TestSnapshotServedWithNonce(t *testing.T) {
	h, _, cache := testServer(t)
	nonce := cache.Store("r1", []byte("JPEGDATA"), time.Now())

	req := httptest.NewRequest(http.MethodGet, "/snapshot/r1?t="+nonce, nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d", rec.Code)
	}
	if rec.Body.String() != "JPEGDATA" {
		t.Errorf("body = %q", rec.Body.String())
	}
	if ct := rec.Header().Get("Content-Type"); ct != "image/jpeg" {
		t.Errorf("Content-Type = %q", ct)
	}
}

func TestSnapshotRejectsWrongNonce(t *testing.T) {
	h, _, cache := testServer(t)
	cache.Store("r1", []byte("JPEGDATA"), time.Now())
	req := httptest.NewRequest(http.MethodGet, "/snapshot/r1?t=wrong", nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusNotFound {
		t.Errorf("expected 404 for a wrong nonce, got %d", rec.Code)
	}
}

func TestHealthz(t *testing.T) {
	h, _, _ := testServer(t)
	req := httptest.NewRequest(http.MethodGet, "/healthz", nil)
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Errorf("expected 200, got %d", rec.Code)
	}
}
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd notifier && go test ./internal/httpapi/`
Expected: FAIL — `NewServer` undefined.

- [ ] **Step 3: Implement `server.go`**

Create `notifier/internal/httpapi/server.go`:

```go
// Package httpapi serves the notifier's HTTP endpoints: device registration
// and snapshot delivery.
package httpapi

import (
	"crypto/subtle"
	"encoding/json"
	"net/http"
	"time"

	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

// NewServer builds the notifier's HTTP handler.
func NewServer(devices *store.Store, snapshots *snapshot.Cache, registrationSecret string) http.Handler {
	s := &server{devices: devices, snapshots: snapshots, secret: registrationSecret}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /devices", s.registerDevice)
	mux.HandleFunc("DELETE /devices/{token}", s.deregisterDevice)
	mux.HandleFunc("GET /snapshot/{reviewID}", s.serveSnapshot)
	mux.HandleFunc("GET /healthz", s.healthz)
	return mux
}

type server struct {
	devices   *store.Store
	snapshots *snapshot.Cache
	secret    string
}

func (s *server) authorized(r *http.Request) bool {
	got := r.Header.Get("X-Registration-Secret")
	return subtle.ConstantTimeCompare([]byte(got), []byte(s.secret)) == 1
}

func (s *server) registerDevice(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	var body struct {
		Token       string `json:"token"`
		Environment string `json:"environment"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body.Token == "" {
		http.Error(w, "bad request", http.StatusBadRequest)
		return
	}
	if body.Environment != "sandbox" && body.Environment != "production" {
		http.Error(w, "environment must be sandbox or production", http.StatusBadRequest)
		return
	}
	if err := s.devices.Upsert(body.Token, body.Environment, time.Now()); err != nil {
		http.Error(w, "storage error", http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusOK)
}

func (s *server) deregisterDevice(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	if err := s.devices.Delete(r.PathValue("token")); err != nil {
		http.Error(w, "storage error", http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusOK)
}

func (s *server) serveSnapshot(w http.ResponseWriter, r *http.Request) {
	reviewID := r.PathValue("reviewID")
	nonce := r.URL.Query().Get("t")
	data, ok := s.snapshots.Get(reviewID, nonce, time.Now())
	if !ok {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	_, _ = w.Write(data)
}

func (s *server) healthz(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte("ok"))
}
```

> **Note:** the Go 1.22+ `net/http.ServeMux` supports method-and-wildcard patterns (`POST /devices`, `DELETE /devices/{token}`, `{reviewID}` path values) — no third-party router needed.

- [ ] **Step 4: Run tests**

Run: `cd notifier && go test ./internal/httpapi/`
Expected: PASS — 6 server tests.

- [ ] **Step 5: Commit**

```bash
git add notifier/internal/httpapi/
git commit -m "$(cat <<'EOF'
feat(notifier): add the HTTP server (devices + snapshot + healthz)

POST/DELETE /devices gate on a constant-time secret comparison;
GET /snapshot/{reviewID} serves the cached JPEG only when the ?t nonce
matches; GET /healthz is the liveness probe. Uses the Go 1.22 ServeMux
method+wildcard routing — no third-party router.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 11: `mqtt` package — the subscriber wrapper

**Files:**
- Create: `notifier/internal/mqtt/subscriber.go`

- [ ] **Step 1: Add the MQTT dependency**

Run:
```bash
cd notifier && go get github.com/eclipse/paho.mqtt.golang
```
Expected: `go.mod`/`go.sum` updated.

- [ ] **Step 2: Implement `subscriber.go`**

This is a thin wrapper over paho — the message *decoding* is already tested in the `review` package, and the *dispatch* logic in `notify`. The wrapper itself is integration glue, verified by the manual MQTT check in Task 13's verification.

Create `notifier/internal/mqtt/subscriber.go`:

```go
// Package mqtt subscribes to a broker topic and hands raw payloads to a
// callback.
package mqtt

import (
	"fmt"
	"log/slog"
	"time"

	mqtt "github.com/eclipse/paho.mqtt.golang"
)

// Subscriber holds a live MQTT connection.
type Subscriber struct {
	client mqtt.Client
}

// Connect dials the broker and subscribes to topic. Every received payload is
// passed to handle. The connection auto-reconnects.
func Connect(broker, username, password, topic string, handle func([]byte)) (*Subscriber, error) {
	opts := mqtt.NewClientOptions().
		AddBroker(broker).
		SetClientID(fmt.Sprintf("refrigate-notifier-%d", time.Now().UnixNano())).
		SetAutoReconnect(true).
		SetConnectRetry(true)
	if username != "" {
		opts.SetUsername(username)
		opts.SetPassword(password)
	}
	opts.SetOnConnectHandler(func(c mqtt.Client) {
		if tok := c.Subscribe(topic, 1, func(_ mqtt.Client, m mqtt.Message) {
			handle(m.Payload())
		}); tok.Wait() && tok.Error() != nil {
			slog.Error("mqtt: subscribe failed", "topic", topic, "err", tok.Error())
		} else {
			slog.Info("mqtt: subscribed", "topic", topic)
		}
	})

	client := mqtt.NewClient(opts)
	if tok := client.Connect(); tok.Wait() && tok.Error() != nil {
		return nil, fmt.Errorf("mqtt connect: %w", tok.Error())
	}
	return &Subscriber{client: client}, nil
}

// Connected reports whether the MQTT link is currently up.
func (s *Subscriber) Connected() bool { return s.client.IsConnected() }

// Close disconnects from the broker.
func (s *Subscriber) Close() { s.client.Disconnect(250) }
```

- [ ] **Step 3: Build to verify it compiles**

Run: `cd notifier && go build ./...`
Expected: builds clean.

- [ ] **Step 4: Commit**

```bash
git add notifier/internal/mqtt/ notifier/go.mod notifier/go.sum
git commit -m "$(cat <<'EOF'
feat(notifier): add the MQTT subscriber wrapper

Connect dials the broker, subscribes to the reviews topic at QoS 1,
and feeds each raw payload to a callback. Auto-reconnect + connect-
retry are on so a broker blip doesn't kill the notifier. Message
decoding and dispatch live in the already-tested review/notify
packages; this wrapper is thin integration glue.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 12: `main.go` — wiring it together

**Files:**
- Create: `notifier/cmd/refrigate-notifier/main.go`

- [ ] **Step 1: Implement `main.go`**

Create `notifier/cmd/refrigate-notifier/main.go`:

```go
// Command refrigate-notifier bridges Frigate review alerts to APNs pushes.
package main

import (
	"log/slog"
	"net/http"
	"os"
	"time"

	"refrigate-notifier/internal/apns"
	"refrigate-notifier/internal/config"
	"refrigate-notifier/internal/frigate"
	"refrigate-notifier/internal/httpapi"
	"refrigate-notifier/internal/mqtt"
	"refrigate-notifier/internal/notify"
	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

func main() {
	cfg, err := config.Load()
	if err != nil {
		slog.Error("config", "err", err)
		os.Exit(1)
	}

	deviceStore, err := store.Open(cfg.DBPath)
	if err != nil {
		slog.Error("open store", "err", err)
		os.Exit(1)
	}
	defer deviceStore.Close()

	apnsClient, err := apns.NewClient(cfg.APNSKeyPath, cfg.APNSKeyID, cfg.APNSTeamID, cfg.APNSTopic)
	if err != nil {
		slog.Error("apns client", "err", err)
		os.Exit(1)
	}

	frigateClient := frigate.NewClient(cfg.FrigateURL, cfg.FrigateUsername, cfg.FrigatePassword)
	snapshots := snapshot.NewCache(10 * time.Minute)
	dispatcher := notify.New(
		frigateClient, apnsClient, deviceStore, snapshots,
		cfg.PublicURL, review.NewDeduper(time.Hour),
	)

	sub, err := mqtt.Connect(cfg.MQTTBroker, cfg.MQTTUsername, cfg.MQTTPassword, cfg.MQTTTopic,
		func(payload []byte) {
			msg, err := review.Decode(payload)
			if err != nil {
				slog.Warn("decode review message", "err", err)
				return
			}
			dispatcher.Handle(msg, time.Now())
		})
	if err != nil {
		slog.Error("mqtt connect", "err", err)
		os.Exit(1)
	}
	defer sub.Close()

	mux := httpapi.NewServer(deviceStore, snapshots, cfg.RegistrationSecret)
	slog.Info("refrigate-notifier listening", "addr", cfg.ListenAddr)
	if err := http.ListenAndServe(cfg.ListenAddr, mux); err != nil {
		slog.Error("http server", "err", err)
		os.Exit(1)
	}
}
```

- [ ] **Step 2: Build the binary**

Run:
```bash
cd notifier && go build ./...
```
Expected: builds clean.

- [ ] **Step 3: Run the whole test suite**

Run:
```bash
cd notifier && go test ./...
```
Expected: every package passes — `review`, `config`, `store`, `snapshot`, `apns`, `frigate`, `notify`, `httpapi`.

- [ ] **Step 4: Vet the code**

Run:
```bash
cd notifier && go vet ./...
```
Expected: no findings.

- [ ] **Step 5: Commit**

```bash
git add notifier/cmd/
git commit -m "$(cat <<'EOF'
feat(notifier): wire main — config, components, MQTT loop, HTTP server

main loads config, opens the store, builds the APNs + Frigate clients,
constructs the dispatcher, connects MQTT (each payload decoded and
dispatched), and serves the HTTP API. Any startup failure exits
non-zero with a logged reason.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 13: Dockerfile, compose snippet, README

**Files:**
- Create: `notifier/Dockerfile`
- Create: `notifier/README.md`

- [ ] **Step 1: Write the Dockerfile**

Create `notifier/Dockerfile`:

```dockerfile
# Build stage
FROM golang:1.23-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# CGO_ENABLED=0 -> a fully static binary (modernc.org/sqlite is pure Go).
RUN CGO_ENABLED=0 go build -o /refrigate-notifier ./cmd/refrigate-notifier

# Runtime stage
FROM gcr.io/distroless/static-debian12
COPY --from=build /refrigate-notifier /refrigate-notifier
EXPOSE 8080
ENTRYPOINT ["/refrigate-notifier"]
```

- [ ] **Step 2: Verify the image builds**

Run:
```bash
cd notifier && docker build -t refrigate-notifier:dev .
```
Expected: `docker build` succeeds. (If Docker isn't installed, note it and skip — the image build is also exercised in deployment.)

- [ ] **Step 3: Write the README**

Create `notifier/README.md`:

```markdown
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
```

- [ ] **Step 4: Commit**

```bash
git add notifier/Dockerfile notifier/README.md
git commit -m "$(cat <<'EOF'
feat(notifier): add Dockerfile and deployment README

Multi-stage build producing a static (CGO_ENABLED=0) binary on a
distroless base. README documents every env var, a docker-compose
snippet that drops alongside Frigate, the HTTP API, and the Apple
Developer prerequisites.

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Final Verification

- [ ] **Step 1: Full test suite + vet**

Run:
```bash
cd notifier && go test ./... && go vet ./...
```
Expected: all packages pass, vet clean. Test count:
- `review` — 5 (smoke + decode + onset(3 cases as subtests count as 1 test func) + update-not-onset + deduper); the `go test` summary reports per-package `ok`.
- `config` — 3 · `store` — 3 · `snapshot` — 4 · `apns` — 2 · `frigate` — 2 · `notify` — 5 · `httpapi` — 6.

- [ ] **Step 2: Manual APNs sandbox check**

This needs a real APNs sandbox device token (available once Plan 2B registers one, or from any APNs test tool). With the notifier running and a token registered via `POST /devices`, publish a synthetic alert to the MQTT broker:

```bash
mosquitto_pub -h <broker> -t frigate/reviews -m '{"type":"new","after":{"id":"test-1","camera":"front_door","severity":"alert","data":{"detections":[],"objects":["person"],"zones":["driveway"]}}}'
```

Expected: the notifier logs a push attempt; with a valid sandbox token the APNs status is 200. (Snapshot is empty here since `detections` is empty — that's the text-only path.)

> If Plan 2B hasn't run yet, this step is deferred to the end of Plan 2B's verification, where a real device token exists. The synthetic-message → dispatcher path is already covered by the `notify` unit tests.

- [ ] **Step 3: Update handoff docs**

Read `.docs/ai/current-state.md` and `.docs/ai/roadmap.md`, then:
- `current-state.md`: note Plan 2A complete, the notifier service builds + tests pass, on branch `phase-2a`.
- `roadmap.md`: check off "Implement Plan 2A — notifier service"; next is Plan 2B.

Commit:
```bash
git add .docs/ai/
git commit -m "$(cat <<'EOF'
chore: roll handoff state forward past Plan 2A

Co-Authored-By: Claude Opus 4.7 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Troubleshooting

**`go` not found** — `brew install go`, then re-open the shell so the new `go` is on `PATH`.

**`modernc.org/sqlite` build is slow the first time** — it's a large pure-Go package; the first `go test`/`go build` compiles it once, then it's cached.

**Docker build can't find `go.sum`** — make sure `go.sum` is committed (it's created by the `go get` steps); the Dockerfile copies `go.mod go.sum` before `go mod download`.

**APNs `BadDeviceToken`** — the device token's environment doesn't match the APNs endpoint. The token's `environment` (sandbox/production) must match how the iOS app was built; the notifier routes by the stored per-device environment, so confirm Plan 2B sends the right value.

**MQTT connects but no pushes** — confirm Frigate is actually publishing to `frigate/reviews` (Frigate needs `mqtt:` enabled and review/detect running). `mosquitto_sub -h <broker> -t frigate/reviews` should print messages when motion happens.
