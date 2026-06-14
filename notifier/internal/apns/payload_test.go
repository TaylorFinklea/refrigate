package apns

import (
	"encoding/json"
	"testing"
)

func TestBuildPayloadFull(t *testing.T) {
	raw := BuildPayload(Notification{
		Title:    "Person — Front Door",
		Body:     "person in driveway",
		ReviewID: "r1",
		Camera:   "front_door",
		EventID:  "e1",
		ImageURL: "https://n/snapshot/r1?t=abc",
	})

	var got map[string]any
	if err := json.Unmarshal(raw, &got); err != nil {
		t.Fatalf("payload is not valid JSON: %v", err)
	}
	aps := got["aps"].(map[string]any)
	alert := aps["alert"].(map[string]any)
	if alert["title"] != "Person — Front Door" || alert["body"] != "person in driveway" {
		t.Errorf("alert = %v", alert)
	}
	if aps["mutable-content"].(float64) != 1 {
		t.Errorf("mutable-content = %v", aps["mutable-content"])
	}
	if aps["category"] != "FRIGATE_ALERT" {
		t.Errorf("category = %v", aps["category"])
	}
	ref := got["refrigate"].(map[string]any)
	if ref["reviewId"] != "r1" || ref["camera"] != "front_door" || ref["eventId"] != "e1" {
		t.Errorf("refrigate = %v", ref)
	}
	if ref["imageURL"] != "https://n/snapshot/r1?t=abc" {
		t.Errorf("imageURL = %v", ref["imageURL"])
	}
}

func TestBuildPayloadSetsThreadIDToCamera(t *testing.T) {
	raw := BuildPayload(Notification{Title: "t", Body: "b", ReviewID: "r", Camera: "front_door"})
	var got map[string]any
	_ = json.Unmarshal(raw, &got)
	aps := got["aps"].(map[string]any)
	if aps["thread-id"] != "front_door" {
		t.Errorf("thread-id = %v, want the camera so a camera's alerts stack on the lock screen", aps["thread-id"])
	}
}

func TestBuildPayloadOmitsEmptyImageURL(t *testing.T) {
	raw := BuildPayload(Notification{
		Title: "Person — Backyard", Body: "person", ReviewID: "r2", Camera: "backyard", EventID: "e2",
	})
	var got map[string]any
	_ = json.Unmarshal(raw, &got)
	ref := got["refrigate"].(map[string]any)
	if _, present := ref["imageURL"]; present {
		t.Error("imageURL should be omitted when empty")
	}
}

// A review with no detections produces a Notification with EventID="". The
// iOS AlertPayload parser treats `eventId` as the deep-link key, so an
// empty-string value would route the tap to a navigation destination with
// id "" — visibly broken. Omitting the key entirely lets the iOS side
// parse it as nil and skip navigation.
func TestBuildPayloadOmitsEmptyEventID(t *testing.T) {
	raw := BuildPayload(Notification{
		Title: "Motion — Yard", Body: "motion", ReviewID: "r3", Camera: "yard",
	})
	var got map[string]any
	_ = json.Unmarshal(raw, &got)
	ref := got["refrigate"].(map[string]any)
	if _, present := ref["eventId"]; present {
		t.Error("eventId should be omitted when empty so iOS sees missing-key, not empty-string")
	}
	if ref["reviewId"] != "r3" {
		t.Errorf("reviewId still required, got %v", ref["reviewId"])
	}
}
