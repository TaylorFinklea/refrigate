// Package snapshot guards alert snapshot JPEGs behind a per-entry nonce and a
// TTL so the notifier can re-serve them to the iOS Notification Service
// Extension without exposing Frigate's authenticated API. The blobs are
// persisted via a Repo (SQLite) so a snapshot survives a notifier restart and a
// push opened later still has its thumbnail.
package snapshot

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"log/slog"
	"time"
)

// Repo persists snapshot blobs keyed by review id. The SQLite store implements
// it; tests use an in-memory fake.
type Repo interface {
	PutSnapshot(reviewID string, data []byte, nonce string, storedAt time.Time) error
	GetSnapshot(reviewID string) (data []byte, nonce string, storedAt time.Time, ok bool, err error)
}

// Cache wraps a Repo with nonce + TTL access control. The Repo bounds its own
// size (so blobs can't grow unbounded); the TTL here bounds staleness.
type Cache struct {
	ttl  time.Duration
	repo Repo
}

// NewCache returns a Cache whose entries are considered valid for ttl.
func NewCache(repo Repo, ttl time.Duration) *Cache {
	return &Cache{ttl: ttl, repo: repo}
}

// Store persists data for reviewID and returns a fresh nonce that Get requires.
// ok is false when the blob could not be persisted, in which case callers must
// not advertise a tokenized URL that the snapshot endpoint cannot serve.
func (c *Cache) Store(reviewID string, data []byte, now time.Time) (nonce string, ok bool) {
	nonce = newNonce()
	if err := c.repo.PutSnapshot(reviewID, data, nonce, now); err != nil {
		slog.Warn("snapshot: persist failed", "review", reviewID, "err", err)
		return "", false
	}
	return nonce, true
}

// Get returns the cached JPEG when the nonce matches and the entry is
// unexpired. The nonce comparison is constant-time so the proxy can't be used
// to probe for valid review IDs via response-time differences.
func (c *Cache) Get(reviewID, nonce string, now time.Time) ([]byte, bool) {
	data, storedNonce, storedAt, ok, err := c.repo.GetSnapshot(reviewID)
	if err != nil {
		slog.Warn("snapshot: load failed", "review", reviewID, "err", err)
		return nil, false
	}
	if !ok {
		return nil, false
	}
	if subtle.ConstantTimeCompare([]byte(storedNonce), []byte(nonce)) != 1 {
		return nil, false
	}
	if now.Sub(storedAt) > c.ttl {
		return nil, false
	}
	return data, true
}

func newNonce() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}
