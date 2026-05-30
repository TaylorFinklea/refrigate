package frigate

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
)

func TestSnapshotLogsInThenFetches(t *testing.T) {
	var loginHits, snapHits int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/login":
			atomic.AddInt32(&loginHits, 1)
			http.SetCookie(w, &http.Cookie{Name: "frigate_token", Value: "tok"})
			w.WriteHeader(http.StatusOK)
		case "/api/events/e1/snapshot.jpg":
			if _, err := r.Cookie("frigate_token"); err != nil {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			atomic.AddInt32(&snapHits, 1)
			_, _ = w.Write([]byte("JPEGDATA"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	c := NewClient(srv.URL, "user", "pass")
	ctx := context.Background()
	data, err := c.Snapshot(ctx, "e1")
	if err != nil {
		t.Fatalf("Snapshot: %v", err)
	}
	if string(data) != "JPEGDATA" {
		t.Errorf("got %q", data)
	}
	if loginHits != 1 || snapHits != 1 {
		t.Errorf("loginHits=%d snapHits=%d", loginHits, snapHits)
	}

	// Second call reuses the cookie — no second login.
	if _, err := c.Snapshot(ctx, "e1"); err != nil {
		t.Fatalf("second Snapshot: %v", err)
	}
	if loginHits != 1 {
		t.Errorf("expected the cookie to be reused, loginHits=%d", loginHits)
	}
}

func TestSnapshotRetriesOn401(t *testing.T) {
	var serverHasToken atomic.Bool // false until login; flips false once to force a relogin
	var logins int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/api/login":
			atomic.AddInt32(&logins, 1)
			serverHasToken.Store(true)
			http.SetCookie(w, &http.Cookie{Name: "frigate_token", Value: "tok"})
			w.WriteHeader(http.StatusOK)
		case "/api/events/e1/snapshot.jpg":
			if !serverHasToken.Load() {
				w.WriteHeader(http.StatusUnauthorized)
				return
			}
			// Expire the session right after serving once, so the next
			// snapshot attempt 401s and forces a relogin.
			serverHasToken.Store(false)
			_, _ = w.Write([]byte("JPEGDATA"))
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	c := NewClient(srv.URL, "user", "pass")
	ctx := context.Background()
	if _, err := c.Snapshot(ctx, "e1"); err != nil { // login + fetch
		t.Fatalf("first: %v", err)
	}
	if _, err := c.Snapshot(ctx, "e1"); err != nil { // 401 -> relogin -> fetch
		t.Fatalf("second: %v", err)
	}
	if logins != 2 {
		t.Errorf("expected 2 logins (initial + relogin), got %d", logins)
	}
}
