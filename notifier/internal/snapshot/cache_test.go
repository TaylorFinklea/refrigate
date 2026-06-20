package snapshot

import (
	"errors"
	"testing"
	"time"
)

// fakeRepo is a single-entry in-memory Repo for exercising the nonce/TTL logic
// without SQLite.
type fakeRepo struct {
	data     []byte
	nonce    string
	storedAt time.Time
	stored   bool
	putErr   error
	getErr   error
}

func (r *fakeRepo) PutSnapshot(_ string, data []byte, nonce string, storedAt time.Time) error {
	if r.putErr != nil {
		return r.putErr
	}
	r.data, r.nonce, r.storedAt, r.stored = data, nonce, storedAt, true
	return nil
}

func (r *fakeRepo) GetSnapshot(_ string) ([]byte, string, time.Time, bool, error) {
	if r.getErr != nil {
		return nil, "", time.Time{}, false, r.getErr
	}
	if !r.stored {
		return nil, "", time.Time{}, false, nil
	}
	return r.data, r.nonce, r.storedAt, true, nil
}

func TestStoreAndGet(t *testing.T) {
	c := NewCache(&fakeRepo{}, 10*time.Minute)
	now := time.Unix(1_000_000, 0)
	nonce, ok := c.Store("review-1", []byte("jpeg-bytes"), now)
	if !ok || nonce == "" {
		t.Fatal("Store should return a non-empty nonce and ok=true")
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
	c := NewCache(&fakeRepo{}, 10*time.Minute)
	now := time.Unix(1_000_000, 0)
	_, _ = c.Store("review-1", []byte("x"), now)
	if _, ok := c.Get("review-1", "wrong-nonce", now); ok {
		t.Error("Get with a wrong nonce must fail")
	}
}

func TestGetRejectsExpired(t *testing.T) {
	c := NewCache(&fakeRepo{}, 10*time.Minute)
	now := time.Unix(1_000_000, 0)
	nonce, ok := c.Store("review-1", []byte("x"), now)
	if !ok {
		t.Fatal("Store should succeed")
	}
	if _, ok := c.Get("review-1", nonce, now.Add(11*time.Minute)); ok {
		t.Error("Get after the TTL must fail")
	}
}

func TestGetMissingIsNotFound(t *testing.T) {
	c := NewCache(&fakeRepo{}, time.Minute)
	if _, ok := c.Get("absent", "n", time.Unix(1_000_000, 0)); ok {
		t.Error("Get for an unstored review must fail")
	}
}

func TestStoreReportsRepoError(t *testing.T) {
	c := NewCache(&fakeRepo{putErr: errors.New("db down")}, time.Minute)
	if nonce, ok := c.Store("review-1", []byte("x"), time.Unix(1_000_000, 0)); ok || nonce != "" {
		t.Errorf("Store on repo error = (%q, %v), want empty nonce and ok=false", nonce, ok)
	}
}

func TestGetSwallowsRepoError(t *testing.T) {
	c := NewCache(&fakeRepo{getErr: errors.New("db down")}, time.Minute)
	if _, ok := c.Get("review-1", "n", time.Unix(1_000_000, 0)); ok {
		t.Error("a repo error must surface as a cache miss, not a panic or a hit")
	}
}

func TestNoncesAreUnique(t *testing.T) {
	c := NewCache(&fakeRepo{}, time.Minute)
	now := time.Unix(1_000_000, 0)
	a, ok := c.Store("r1", []byte("x"), now)
	if !ok {
		t.Fatal("first Store should succeed")
	}
	b, ok := c.Store("r2", []byte("y"), now)
	if !ok {
		t.Fatal("second Store should succeed")
	}
	if a == b {
		t.Error("each Store call should mint a distinct nonce")
	}
}
