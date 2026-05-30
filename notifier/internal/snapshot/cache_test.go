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

// At the max-entries cap, Store evicts the oldest entry instead of letting
// the in-memory map grow unbounded.
func TestStoreEvictsOldestAtCap(t *testing.T) {
	c := NewCache(time.Hour)
	base := time.Unix(1_000_000, 0)
	// Fill exactly to the cap with strictly increasing storedAt.
	for i := 0; i < maxEntries; i++ {
		c.Store(fmtID(i), []byte("x"), base.Add(time.Duration(i)*time.Second))
	}
	if got := c.Len(); got != maxEntries {
		t.Fatalf("len at cap = %d, want %d", got, maxEntries)
	}
	// One more entry forces eviction.
	c.Store("overflow", []byte("y"), base.Add(time.Duration(maxEntries)*time.Second))
	if got := c.Len(); got != maxEntries {
		t.Fatalf("len after eviction = %d, want %d", got, maxEntries)
	}
	// The first entry (oldest storedAt) must be gone.
	if _, ok := c.m[fmtID(0)]; ok {
		t.Error("oldest entry should have been evicted at the cap")
	}
	// The overflow entry must be present.
	if _, ok := c.m["overflow"]; !ok {
		t.Error("new entry not stored")
	}
}

func fmtID(i int) string {
	return "review-" + itoa(i)
}

func itoa(i int) string {
	if i == 0 {
		return "0"
	}
	digits := []byte{}
	for i > 0 {
		digits = append([]byte{byte('0' + i%10)}, digits...)
		i /= 10
	}
	return string(digits)
}
