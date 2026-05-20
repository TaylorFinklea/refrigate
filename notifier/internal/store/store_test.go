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
