// Package httpapi serves the notifier's HTTP endpoints: device registration
// and snapshot delivery.
package httpapi

import (
	"crypto/subtle"
	"encoding/json"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"

	"golang.org/x/time/rate"

	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

// LivenessProbe reports the readiness of a dependency that the notifier
// can't function without (currently: MQTT broker connection).
type LivenessProbe interface {
	Connected() bool
}

const (
	// Bound on the JSON body of POST /devices. A registration body is well
	// under 256 bytes (token + environment); 4 KiB is generous and stops a
	// trivial OOM by a 100 MiB request.
	maxRegisterBody = 4 << 10

	// Per-IP rate limit on POST /devices and DELETE /devices/{token}.
	// 10 req/min is generous for a legitimate client (which registers
	// approximately once per launch) and ruinous for a brute-force attempt
	// on the registration secret.
	devicesRateLimit = rate.Limit(10.0 / 60.0) // 10 / minute
	devicesRateBurst = 5

	// Sleep on auth-rejected requests to make brute force uneconomic even
	// when the secret has low entropy. The legitimate client never sees
	// this path on the happy path.
	authFailSleep = 300 * time.Millisecond
)

// NewServer builds the notifier's HTTP handler.
func NewServer(devices *store.Store, snapshots *snapshot.Cache, registrationSecret string, mqtt LivenessProbe) http.Handler {
	s := &server{
		devices:   devices,
		snapshots: snapshots,
		secret:    registrationSecret,
		mqtt:      mqtt,
		limiters:  map[string]*ipLimiter{},
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /devices", s.registerDevice)
	mux.HandleFunc("DELETE /devices/{token}", s.deregisterDevice)
	mux.HandleFunc("GET /snapshot/{reviewID}", s.serveSnapshot)
	mux.HandleFunc("GET /healthz", s.healthz)
	mux.HandleFunc("GET /readyz", s.readyz)
	return mux
}

type server struct {
	devices   *store.Store
	snapshots *snapshot.Cache
	secret    string
	mqtt      LivenessProbe

	limiterMu sync.Mutex
	limiters  map[string]*ipLimiter
}

type ipLimiter struct {
	limiter  *rate.Limiter
	lastSeen time.Time
}

// allow returns false if requests from ip should be rate-limited. The per-IP
// table is GC'd lazily — entries unused for an hour are pruned on each call.
func (s *server) allow(ip string, now time.Time) bool {
	s.limiterMu.Lock()
	defer s.limiterMu.Unlock()
	entry, ok := s.limiters[ip]
	if !ok {
		entry = &ipLimiter{limiter: rate.NewLimiter(devicesRateLimit, devicesRateBurst)}
		s.limiters[ip] = entry
	}
	entry.lastSeen = now
	// Drop entries unused for > 1h so a long-running process doesn't grow
	// the limiter table forever from one-off scanner IPs.
	for k, v := range s.limiters {
		if now.Sub(v.lastSeen) > time.Hour {
			delete(s.limiters, k)
		}
	}
	return entry.limiter.Allow()
}

// clientIP returns the source IP used for per-client rate limiting. The
// notifier is deployed behind the user's trusted reverse proxy, which must
// strip/sanitize incoming X-Forwarded-For and X-Real-IP headers before adding
// its own. Under that trust boundary, X-Forwarded-For's left-most address is
// the original client per the de-facto standard; X-Real-IP is a single-hop
// fallback. If no trusted header is present, fall back to RemoteAddr.
func clientIP(r *http.Request) string {
	if ip := firstForwardedFor(r.Header.Get("X-Forwarded-For")); ip != "" {
		return ip
	}
	if ip := parseIPHeader(r.Header.Get("X-Real-IP")); ip != "" {
		return ip
	}
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func firstForwardedFor(header string) string {
	for _, part := range strings.Split(header, ",") {
		if ip := parseIPHeader(part); ip != "" {
			return ip
		}
	}
	return ""
}

func parseIPHeader(value string) string {
	value = strings.TrimSpace(value)
	if value == "" {
		return ""
	}
	ip := net.ParseIP(value)
	if ip == nil {
		return ""
	}
	return ip.String()
}

func (s *server) authorized(r *http.Request) bool {
	got := r.Header.Get("X-Registration-Secret")
	return subtle.ConstantTimeCompare([]byte(got), []byte(s.secret)) == 1
}

func (s *server) registerDevice(w http.ResponseWriter, r *http.Request) {
	if !s.allow(clientIP(r), time.Now()) {
		http.Error(w, "too many requests", http.StatusTooManyRequests)
		return
	}
	if !s.authorized(r) {
		time.Sleep(authFailSleep)
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	r.Body = http.MaxBytesReader(w, r.Body, maxRegisterBody)
	var body struct {
		Token       string `json:"token"`
		Environment string `json:"environment"`
	}
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&body); err != nil || body.Token == "" {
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
	if !s.allow(clientIP(r), time.Now()) {
		http.Error(w, "too many requests", http.StatusTooManyRequests)
		return
	}
	if !s.authorized(r) {
		time.Sleep(authFailSleep)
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

// readyz reports 200 when the MQTT subscription is up and 503 otherwise, so
// HA and external monitoring can distinguish "process running" (healthz) from
// "actually able to deliver pushes" (readyz).
func (s *server) readyz(w http.ResponseWriter, _ *http.Request) {
	if s.mqtt != nil && !s.mqtt.Connected() {
		http.Error(w, "mqtt not connected", http.StatusServiceUnavailable)
		return
	}
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write([]byte("ready"))
}
