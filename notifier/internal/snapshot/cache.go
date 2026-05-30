// Package snapshot holds alert snapshot JPEGs in memory so the notifier can
// re-serve them to the iOS Notification Service Extension without exposing
// Frigate's authenticated API.
package snapshot

import (
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"sync"
	"time"
)

// maxEntries bounds the cache so a long-running notifier under a high alert
// rate doesn't accumulate snapshots forever between TTL sweeps. When Store
// would push past this, the oldest entry is evicted before insert.
const maxEntries = 256

type entry struct {
	data     []byte
	nonce    string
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
// Older entries are evicted both by TTL and by a max-entry cap so memory is
// bounded even when alerts arrive faster than they expire.
func (c *Cache) Store(reviewID string, data []byte, now time.Time) string {
	nonce := newNonce()
	c.mu.Lock()
	defer c.mu.Unlock()
	c.pruneLocked(now)
	if len(c.m) >= maxEntries {
		c.evictOldestLocked()
	}
	c.m[reviewID] = entry{data: data, nonce: nonce, storedAt: now}
	return nonce
}

// Get returns the cached JPEG when the nonce matches and the entry is unexpired.
// The nonce comparison is constant-time so the proxy can't be used to probe
// for valid review IDs via response-time differences.
func (c *Cache) Get(reviewID, nonce string, now time.Time) ([]byte, bool) {
	c.mu.Lock()
	defer c.mu.Unlock()
	e, ok := c.m[reviewID]
	if !ok {
		return nil, false
	}
	if subtle.ConstantTimeCompare([]byte(e.nonce), []byte(nonce)) != 1 {
		return nil, false
	}
	if now.Sub(e.storedAt) > c.ttl {
		return nil, false
	}
	return e.data, true
}

// Len returns the number of entries currently cached; exposed for tests.
func (c *Cache) Len() int {
	c.mu.Lock()
	defer c.mu.Unlock()
	return len(c.m)
}

func (c *Cache) pruneLocked(now time.Time) {
	for id, e := range c.m {
		if now.Sub(e.storedAt) > c.ttl {
			delete(c.m, id)
		}
	}
}

func (c *Cache) evictOldestLocked() {
	var oldestID string
	var oldestAt time.Time
	for id, e := range c.m {
		if oldestID == "" || e.storedAt.Before(oldestAt) {
			oldestID = id
			oldestAt = e.storedAt
		}
	}
	if oldestID != "" {
		delete(c.m, oldestID)
	}
}

func newNonce() string {
	b := make([]byte, 16)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}
