package store

import (
	"fmt"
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

func TestSnapshotPutAndGet(t *testing.T) {
	s := tempStore(t)
	now := time.Unix(1_000_000, 0)
	if err := s.PutSnapshot("r1", []byte("jpeg"), "nonce1", now); err != nil {
		t.Fatalf("PutSnapshot: %v", err)
	}
	data, nonce, storedAt, ok, err := s.GetSnapshot("r1")
	if err != nil || !ok {
		t.Fatalf("GetSnapshot: ok=%v err=%v", ok, err)
	}
	if string(data) != "jpeg" || nonce != "nonce1" || !storedAt.Equal(now) {
		t.Errorf("got data=%q nonce=%q storedAt=%v", data, nonce, storedAt)
	}
}

func TestSnapshotSurvivesReopen(t *testing.T) {
	path := filepath.Join(t.TempDir(), "persist.db")
	s, err := Open(path)
	if err != nil {
		t.Fatalf("open: %v", err)
	}
	_ = s.PutSnapshot("r1", []byte("jpeg"), "n", time.Unix(1_000_000, 0))
	s.Close()

	// Reopen (simulates a notifier restart): the snapshot must still be there
	// so a push opened after the restart keeps its thumbnail.
	s2, err := Open(path)
	if err != nil {
		t.Fatalf("reopen: %v", err)
	}
	defer s2.Close()
	data, _, _, ok, _ := s2.GetSnapshot("r1")
	if !ok || string(data) != "jpeg" {
		t.Error("snapshot must survive a restart (persisted, not in-memory)")
	}
}

func TestSnapshotGetMissing(t *testing.T) {
	s := tempStore(t)
	if _, _, _, ok, err := s.GetSnapshot("nope"); ok || err != nil {
		t.Errorf("missing snapshot: ok=%v err=%v", ok, err)
	}
}

func TestSnapshotCapsTable(t *testing.T) {
	s := tempStore(t)
	base := time.Unix(1_000_000, 0)
	for i := 0; i < maxSnapshots+10; i++ {
		_ = s.PutSnapshot(fmt.Sprintf("r%d", i), []byte("x"), "n", base.Add(time.Duration(i)*time.Second))
	}
	n, err := s.snapshotCount()
	if err != nil {
		t.Fatal(err)
	}
	if n != maxSnapshots {
		t.Errorf("snapshot count = %d, want capped at %d", n, maxSnapshots)
	}
	if _, _, _, ok, _ := s.GetSnapshot("r0"); ok {
		t.Error("the oldest snapshot should be pruned at the cap")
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
