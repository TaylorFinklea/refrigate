package httpapi

import (
	"fmt"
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
	cache := snapshot.NewCache(s, time.Minute)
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
	nonce, ok := cache.Store("r1", []byte("JPEGDATA"), time.Now())
	if !ok {
		t.Fatal("cache Store should succeed")
	}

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
	_, _ = cache.Store("r1", []byte("JPEGDATA"), time.Now())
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

// readyz reports the MQTT broker health, not the process. A flapping broker
// must surface as 503 so external monitoring distinguishes "process alive"
// from "actually able to deliver pushes".
func TestReadyzMirrorsMQTTConnectedness(t *testing.T) {
	probe := &flappingProbe{}
	s, err := store.Open(t.TempDir() + "/h.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	defer s.Close()
	h := NewServer(s, snapshot.NewCache(s, time.Minute), "s3cret", probe)

	probe.up = true
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/readyz", nil))
	if rec.Code != http.StatusOK {
		t.Errorf("connected: expected 200, got %d", rec.Code)
	}

	probe.up = false
	rec = httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/readyz", nil))
	if rec.Code != http.StatusServiceUnavailable {
		t.Errorf("disconnected: expected 503, got %d", rec.Code)
	}
}

type flappingProbe struct{ up bool }

func (p *flappingProbe) Connected() bool { return p.up }

// MaxBytesReader caps the registration body at 4 KiB to stop a trivial
// memory-exhaustion attack via a multi-MB JSON request.
func TestRegisterDeviceRejectsOversizeBody(t *testing.T) {
	h, _, _ := testServer(t)
	// Pad the token to push the body well past 4 KiB.
	huge := `{"token":"` + strings.Repeat("a", 5000) + `","environment":"sandbox"}`
	req := httptest.NewRequest(http.MethodPost, "/devices", strings.NewReader(huge))
	req.Header.Set("X-Registration-Secret", "s3cret")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadRequest {
		// json.Decoder surfaces the MaxBytesReader limit as a decode error,
		// which the handler converts to 400. The semantic is "rejected",
		// the bytes never crossed into Go memory beyond the cap.
		t.Errorf("expected 400 for oversize body, got %d", rec.Code)
	}
}

// DisallowUnknownFields blocks payloads with extra keys so a future schema
// change can't be ambiguously parsed by the running notifier.
func TestRegisterDeviceRejectsUnknownFields(t *testing.T) {
	h, _, _ := testServer(t)
	body := `{"token":"abc","environment":"sandbox","extra":"surprise"}`
	req := httptest.NewRequest(http.MethodPost, "/devices", strings.NewReader(body))
	req.Header.Set("X-Registration-Secret", "s3cret")
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Errorf("expected 400 for unknown field, got %d", rec.Code)
	}
}

// The per-IP rate limiter must shed traffic after the burst is exhausted.
// 10 req/min with burst 5 means rapid-fire requests from the same IP get
// 429 once the burst is gone; the limiter never blocks indefinitely.
func TestRegisterDeviceRateLimitsPerIP(t *testing.T) {
	h, _, _ := testServer(t)
	allowed := 0
	limited := 0
	for i := 0; i < 20; i++ {
		req := httptest.NewRequest(http.MethodPost, "/devices",
			strings.NewReader(`{"token":"x","environment":"sandbox"}`))
		req.RemoteAddr = "203.0.113.7:5555"
		req.Header.Set("X-Registration-Secret", "s3cret")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		switch rec.Code {
		case http.StatusOK:
			allowed++
		case http.StatusTooManyRequests:
			limited++
		}
	}
	if allowed == 0 {
		t.Errorf("expected the burst (5) to allow some requests, got %d allowed", allowed)
	}
	if limited == 0 {
		t.Errorf("expected the limiter to engage after the burst, got %d limited / %d allowed", limited, allowed)
	}
}

func TestRegisterDeviceRateLimitUsesForwardedClientIP(t *testing.T) {
	h, _, _ := testServer(t)
	for i := 0; i < 10; i++ {
		req := httptest.NewRequest(http.MethodPost, "/devices",
			strings.NewReader(`{"token":"x","environment":"sandbox"}`))
		req.RemoteAddr = "192.0.2.10:5555" // trusted reverse proxy hop
		req.Header.Set("X-Forwarded-For", fmt.Sprintf("198.51.100.%d", i+1))
		req.Header.Set("X-Registration-Secret", "s3cret")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code == http.StatusTooManyRequests {
			t.Fatalf("request %d was rate-limited by proxy IP; forwarded clients must get separate buckets", i+1)
		}
		if rec.Code != http.StatusOK {
			t.Fatalf("request %d status = %d, want 200", i+1, rec.Code)
		}
	}
}
