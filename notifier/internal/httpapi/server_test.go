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

// alwaysReady satisfies LivenessProbe with a constant "ready" so tests
// don't need to stand up an MQTT broker.
type alwaysReady struct{}

func (alwaysReady) Connected() bool { return true }

func testServer(t *testing.T) (http.Handler, *store.Store, *snapshot.Cache) {
	t.Helper()
	s, err := store.Open(t.TempDir() + "/h.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	cache := snapshot.NewCache(time.Minute)
	return NewServer(s, cache, "s3cret", alwaysReady{}), s, cache
}

func TestRegisterDeviceRequiresSecret(t *testing.T) {
	h, _, _ := testServer(t)
	req := httptest.NewRequest(http.MethodPost, "/devices",
		strings.NewReader(`{"token":"abc","environment":"sandbox"}`))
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
