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
