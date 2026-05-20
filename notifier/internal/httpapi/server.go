// Package httpapi serves the notifier's HTTP endpoints: device registration
// and snapshot delivery.
package httpapi

import (
	"crypto/subtle"
	"encoding/json"
	"net/http"
	"time"

	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

// NewServer builds the notifier's HTTP handler.
func NewServer(devices *store.Store, snapshots *snapshot.Cache, registrationSecret string) http.Handler {
	s := &server{devices: devices, snapshots: snapshots, secret: registrationSecret}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /devices", s.registerDevice)
	mux.HandleFunc("DELETE /devices/{token}", s.deregisterDevice)
	mux.HandleFunc("GET /snapshot/{reviewID}", s.serveSnapshot)
	mux.HandleFunc("GET /healthz", s.healthz)
	return mux
}

type server struct {
	devices   *store.Store
	snapshots *snapshot.Cache
	secret    string
}

func (s *server) authorized(r *http.Request) bool {
	got := r.Header.Get("X-Registration-Secret")
	return subtle.ConstantTimeCompare([]byte(got), []byte(s.secret)) == 1
}

func (s *server) registerDevice(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	var body struct {
		Token       string `json:"token"`
		Environment string `json:"environment"`
	}
	if err := json.NewDecoder(r.Body).Decode(&body); err != nil || body.Token == "" {
		http.Error(w, "bad request", http.StatusBadRequest)
		return
	}
	if body.Environment != "sandbox" && body.Environment != "production" {
		http.Error(w, "environment must be sandbox or production", http.StatusBadRequest)
		return
	}
	if err := s.devices.Upsert(body.Token, body.Environment, time.Now()); err != nil {
		http.Error(w, "storage error", http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusOK)
}

func (s *server) deregisterDevice(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	if err := s.devices.Delete(r.PathValue("token")); err != nil {
		http.Error(w, "storage error", http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusOK)
}

func (s *server) serveSnapshot(w http.ResponseWriter, r *http.Request) {
	reviewID := r.PathValue("reviewID")
	nonce := r.URL.Query().Get("t")
	data, ok := s.snapshots.Get(reviewID, nonce, time.Now())
	if !ok {
		http.Error(w, "not found", http.StatusNotFound)
		return
	}
	w.Header().Set("Content-Type", "image/jpeg")
	_, _ = w.Write(data)
}

func (s *server) healthz(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte("ok"))
}
