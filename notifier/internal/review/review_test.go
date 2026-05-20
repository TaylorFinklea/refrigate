package review

import (
	"testing"
	"time"
)

const newAlertJSON = `{
  "type": "new",
  "before": null,
  "after": {
    "id": "1779270687.850353-nqcwdb",
    "camera": "front_door",
    "start_time": 1779270687.85,
    "end_time": null,
    "severity": "alert",
    "data": { "detections": ["1779270687.111-aaa"], "objects": ["person"], "zones": ["driveway"] }
  }
}`

const newDetectionJSON = `{
  "type": "new",
  "after": {
    "id": "d1", "camera": "backyard", "severity": "detection",
    "data": { "detections": ["e1"], "objects": ["dog"], "zones": [] }
  }
}`

const upgradeJSON = `{
  "type": "update",
  "before": { "id": "u1", "camera": "deck", "severity": "detection", "data": {} },
  "after":  { "id": "u1", "camera": "deck", "severity": "alert",
              "data": { "detections": ["e9"], "objects": ["person"], "zones": [] } }
}`

func TestDecodeNewAlert(t *testing.T) {
	msg, err := Decode([]byte(newAlertJSON))
	if err != nil {
		t.Fatalf("decode: %v", err)
	}
	if msg.Type != "new" || msg.After == nil {
		t.Fatalf("unexpected message: %+v", msg)
	}
	if msg.After.ID != "1779270687.850353-nqcwdb" || msg.After.Camera != "front_door" {
		t.Errorf("wrong id/camera: %+v", msg.After)
	}
	if msg.After.Severity != "alert" {
		t.Errorf("severity = %q", msg.After.Severity)
	}
	if len(msg.After.Data.Objects) != 1 || msg.After.Data.Objects[0] != "person" {
		t.Errorf("objects = %v", msg.After.Data.Objects)
	}
	if len(msg.After.Data.Detections) != 1 || msg.After.Data.Detections[0] != "1779270687.111-aaa" {
		t.Errorf("detections = %v", msg.After.Data.Detections)
	}
}

func TestIsAlertOnset(t *testing.T) {
	cases := []struct {
		name string
		json string
		want bool
	}{
		{"new alert", newAlertJSON, true},
		{"new detection", newDetectionJSON, false},
		{"detection upgraded to alert", upgradeJSON, true},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			msg, err := Decode([]byte(c.json))
			if err != nil {
				t.Fatalf("decode: %v", err)
			}
			if got := msg.IsAlertOnset(); got != c.want {
				t.Errorf("IsAlertOnset() = %v, want %v", got, c.want)
			}
		})
	}
}

func TestUpdateStayingAlertIsNotOnset(t *testing.T) {
	const stillAlert = `{"type":"update",
	  "before":{"id":"x","severity":"alert","data":{}},
	  "after":{"id":"x","severity":"alert","data":{}}}`
	msg, err := Decode([]byte(stillAlert))
	if err != nil {
		t.Fatalf("decode: %v", err)
	}
	if msg.IsAlertOnset() {
		t.Error("an already-alert update should not be an onset")
	}
}

func TestDeduperSuppressesRepeats(t *testing.T) {
	d := NewDeduper(time.Hour)
	now := time.Unix(1_000_000, 0)
	if !d.ShouldNotify("review-1", now) {
		t.Fatal("first sighting should notify")
	}
	if d.ShouldNotify("review-1", now.Add(time.Minute)) {
		t.Error("repeat within TTL should be suppressed")
	}
	if !d.ShouldNotify("review-1", now.Add(2*time.Hour)) {
		t.Error("after TTL the id should notify again")
	}
	if !d.ShouldNotify("review-2", now) {
		t.Error("a different id should notify")
	}
}
