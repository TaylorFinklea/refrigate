package notify

import (
	"context"
	"encoding/json"
	"errors"
	"sync"
	"testing"
	"time"

	"refrigate-notifier/internal/apns"
	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

type fakeFrigate struct {
	data []byte
	err  error
}

func (f fakeFrigate) Snapshot(_ context.Context, _ string) ([]byte, error) {
	return f.data, f.err
}

type failingSnapshotRepo struct{}

func (failingSnapshotRepo) PutSnapshot(string, []byte, string, time.Time) error {
	return errors.New("db down")
}

func (failingSnapshotRepo) GetSnapshot(string) ([]byte, string, time.Time, bool, error) {
	return nil, "", time.Time{}, false, nil
}

type sentPush struct {
	token, environment string
	payload            []byte
	opts               apns.SendOptions
}

type fakePusher struct {
	mu      sync.Mutex
	sent    []sentPush
	results map[string]apns.SendResult // token -> result to return; default 200
	errs    map[string]error           // token -> err to return instead of result
}

func (p *fakePusher) Send(_ context.Context, token, environment string, payload []byte, opts apns.SendOptions) (apns.SendResult, error) {
	p.mu.Lock()
	p.sent = append(p.sent, sentPush{token, environment, payload, opts})
	p.mu.Unlock()
	if err, ok := p.errs[token]; ok {
		return apns.SendResult{}, err
	}
	if r, ok := p.results[token]; ok {
		return r, nil
	}
	return apns.SendResult{StatusCode: 200, ApnsID: "apns-id-" + token}, nil
}

func newAlert(reviewID string) review.Message {
	return review.Message{
		Type: "new",
		After: &review.Item{
			ID: reviewID, Camera: "front_door", Severity: "alert",
			Data: review.Data{
				Detections: []string{"e1"},
				Objects:    []string{"person"},
				Zones:      []string{"driveway"},
			},
		},
	}
}

func newDispatcher(t *testing.T, frig fakeFrigate, pusher Pusher) (*Dispatcher, *store.Store) {
	t.Helper()
	s, err := store.Open(t.TempDir() + "/d.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	d := New(frig, pusher, s, snapshot.NewCache(s, time.Minute),
		"https://n", review.NewDeduper(time.Hour))
	return d, s
}

func TestHandleSendsToAllDevices(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)
	_ = s.Upsert("tokB", "production", now)

	d.Handle(context.Background(), newAlert("r1"), now)

	if len(pusher.sent) != 2 {
		t.Fatalf("expected 2 pushes, got %d", len(pusher.sent))
	}
	var payload map[string]any
	_ = json.Unmarshal(pusher.sent[0].payload, &payload)
	ref := payload["refrigate"].(map[string]any)
	if ref["camera"] != "front_door" || ref["eventId"] != "e1" {
		t.Errorf("payload refrigate = %v", ref)
	}
	if _, hasImage := ref["imageURL"]; !hasImage {
		t.Error("a successful snapshot fetch should populate imageURL")
	}
}

func TestHandleSetsCollapseAndExpiration(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)

	if len(pusher.sent) != 1 {
		t.Fatalf("want 1 push, got %d", len(pusher.sent))
	}
	opts := pusher.sent[0].opts
	if opts.CollapseID != "r1" {
		t.Errorf("CollapseID = %q, want the review id so a re-send collapses", opts.CollapseID)
	}
	if !opts.Expiration.Equal(now.Add(time.Hour)) {
		t.Errorf("Expiration = %v, want now+1h", opts.Expiration)
	}
}

func TestHandleIgnoresNonAlerts(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	_ = s.Upsert("tokA", "sandbox", time.Unix(1_000_000, 0))

	detection := review.Message{Type: "new", After: &review.Item{ID: "d1", Severity: "detection"}}
	d.Handle(context.Background(), detection, time.Unix(1_000_000, 0))

	if len(pusher.sent) != 0 {
		t.Errorf("a detection must not push, got %d", len(pusher.sent))
	}
}

func TestHandleDedupesAfterSuccessfulDispatch(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)
	d.Handle(context.Background(), newAlert("r1"), now.Add(time.Minute)) // same review id

	if len(pusher.sent) != 1 {
		t.Errorf("the same review id should push once after a successful dispatch, got %d", len(pusher.sent))
	}
}

func TestHandleRetriesSameReviewAfterFailedPush(t *testing.T) {
	pusher := &fakePusher{errs: map[string]error{"tokA": errors.New("apns down")}}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)
	pusher.errs = nil
	d.Handle(context.Background(), newAlert("r1"), now.Add(time.Minute))

	if len(pusher.sent) != 2 {
		t.Fatalf("failed dispatch must not commit dedup; got %d send attempts", len(pusher.sent))
	}
}

func TestHandleStillPushesWhenSnapshotFails(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{err: errors.New("boom")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)

	if len(pusher.sent) != 1 {
		t.Fatalf("a snapshot failure must not block the push, got %d", len(pusher.sent))
	}
	assertNoImageURL(t, pusher.sent[0].payload)
}

func TestHandleOmitsImageURLWhenSnapshotPersistFails(t *testing.T) {
	pusher := &fakePusher{}
	s, err := store.Open(t.TempDir() + "/d.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	cache := snapshot.NewCache(failingSnapshotRepo{}, time.Minute)
	d := New(fakeFrigate{data: []byte("JPEG")}, pusher, s, cache, "https://n", review.NewDeduper(time.Hour))
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)

	if len(pusher.sent) != 1 {
		t.Fatalf("snapshot persist failure must not block text-only push, got %d", len(pusher.sent))
	}
	assertNoImageURL(t, pusher.sent[0].payload)
}

func assertNoImageURL(t *testing.T, payloadBytes []byte) {
	t.Helper()
	var payload map[string]any
	if err := json.Unmarshal(payloadBytes, &payload); err != nil {
		t.Fatalf("payload json: %v", err)
	}
	ref := payload["refrigate"].(map[string]any)
	if _, hasImage := ref["imageURL"]; hasImage {
		t.Error("imageURL must be omitted when the snapshot could not be served")
	}
}

func TestHandlePrunesUnregisteredTokens(t *testing.T) {
	pusher := &fakePusher{results: map[string]apns.SendResult{
		"dead": {StatusCode: 410, ApnsID: "x", Reason: "Unregistered"},
	}}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("dead", "sandbox", now)
	_ = s.Upsert("live", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)

	devices, _ := s.All()
	if len(devices) != 1 || devices[0].Token != "live" {
		t.Errorf("a 410 token should be pruned, remaining: %v", devices)
	}
}

func TestHandleBadDeviceTokenSwapsEnvironment(t *testing.T) {
	// Token registered as sandbox but actually a production token —
	// sandbox returns 400 BadDeviceToken, then production succeeds.
	pusher := &fakePusher{}
	// First call returns 400 BadDeviceToken; second call (the retry on
	// the other env) returns 200.
	calls := 0
	pusher.results = nil
	pusher.errs = nil
	originalSend := pusher.Send
	_ = originalSend
	// Use a dedicated stub for ordering-sensitive behavior.
	stub := &orderedPusher{
		responses: []apns.SendResult{
			{StatusCode: 400, ApnsID: "first", Reason: "BadDeviceToken"},
			{StatusCode: 200, ApnsID: "second"},
		},
	}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, &fakePusherWrapper{stub})
	_ = calls
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("rotated", "sandbox", now)

	d.Handle(context.Background(), newAlert("r1"), now)

	devices, _ := s.All()
	if len(devices) != 1 {
		t.Fatalf("device should remain after env correction, got %d", len(devices))
	}
	if devices[0].Environment != "production" {
		t.Errorf("environment should have been corrected to production, got %s", devices[0].Environment)
	}
	if len(stub.calls) != 2 {
		t.Errorf("expected one initial + one retry call, got %d", len(stub.calls))
	}
	if stub.calls[0].env == stub.calls[1].env {
		t.Errorf("retry must use the opposite environment; both = %s", stub.calls[0].env)
	}
}

type orderedPusher struct {
	responses []apns.SendResult
	calls     []struct {
		token, env string
	}
}

func (p *orderedPusher) next() apns.SendResult {
	if len(p.responses) == 0 {
		return apns.SendResult{StatusCode: 200}
	}
	r := p.responses[0]
	p.responses = p.responses[1:]
	return r
}

type fakePusherWrapper struct {
	stub *orderedPusher
}

func (w *fakePusherWrapper) Send(_ context.Context, token, env string, _ []byte, _ apns.SendOptions) (apns.SendResult, error) {
	w.stub.calls = append(w.stub.calls, struct{ token, env string }{token, env})
	return w.stub.next(), nil
}
