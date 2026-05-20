package notify

import (
	"encoding/json"
	"errors"
	"testing"
	"time"

	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

type fakeFrigate struct {
	data []byte
	err  error
}

func (f fakeFrigate) Snapshot(string) ([]byte, error) { return f.data, f.err }

type sentPush struct {
	token, environment string
	payload            []byte
}

type fakePusher struct {
	sent     []sentPush
	statuses map[string]int // token -> status to return
}

func (p *fakePusher) Send(token, environment string, payload []byte) (int, error) {
	p.sent = append(p.sent, sentPush{token, environment, payload})
	if s, ok := p.statuses[token]; ok {
		return s, nil
	}
	return 200, nil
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

func newDispatcher(t *testing.T, frig fakeFrigate, pusher *fakePusher) (*Dispatcher, *store.Store) {
	t.Helper()
	s, err := store.Open(t.TempDir() + "/d.db")
	if err != nil {
		t.Fatalf("store: %v", err)
	}
	t.Cleanup(func() { s.Close() })
	d := New(frig, pusher, s, snapshot.NewCache(time.Minute),
		"https://n", review.NewDeduper(time.Hour))
	return d, s
}

func TestHandleSendsToAllDevices(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)
	_ = s.Upsert("tokB", "production", now)

	d.Handle(newAlert("r1"), now)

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

func TestHandleIgnoresNonAlerts(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	_ = s.Upsert("tokA", "sandbox", time.Unix(1_000_000, 0))

	detection := review.Message{Type: "new", After: &review.Item{ID: "d1", Severity: "detection"}}
	d.Handle(detection, time.Unix(1_000_000, 0))

	if len(pusher.sent) != 0 {
		t.Errorf("a detection must not push, got %d", len(pusher.sent))
	}
}

func TestHandleDedupes(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(newAlert("r1"), now)
	d.Handle(newAlert("r1"), now.Add(time.Minute)) // same review id

	if len(pusher.sent) != 1 {
		t.Errorf("the same review id should push once, got %d", len(pusher.sent))
	}
}

func TestHandleStillPushesWhenSnapshotFails(t *testing.T) {
	pusher := &fakePusher{}
	d, s := newDispatcher(t, fakeFrigate{err: errors.New("boom")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("tokA", "sandbox", now)

	d.Handle(newAlert("r1"), now)

	if len(pusher.sent) != 1 {
		t.Fatalf("a snapshot failure must not block the push, got %d", len(pusher.sent))
	}
	var payload map[string]any
	_ = json.Unmarshal(pusher.sent[0].payload, &payload)
	ref := payload["refrigate"].(map[string]any)
	if _, hasImage := ref["imageURL"]; hasImage {
		t.Error("imageURL must be omitted when the snapshot failed")
	}
}

func TestHandlePrunesUnregisteredTokens(t *testing.T) {
	pusher := &fakePusher{statuses: map[string]int{"dead": 410}}
	d, s := newDispatcher(t, fakeFrigate{data: []byte("JPEG")}, pusher)
	now := time.Unix(1_000_000, 0)
	_ = s.Upsert("dead", "sandbox", now)
	_ = s.Upsert("live", "sandbox", now)

	d.Handle(newAlert("r1"), now)

	devices, _ := s.All()
	if len(devices) != 1 || devices[0].Token != "live" {
		t.Errorf("a 410 token should be pruned, remaining: %v", devices)
	}
}
