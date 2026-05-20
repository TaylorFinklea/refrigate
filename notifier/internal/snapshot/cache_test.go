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
