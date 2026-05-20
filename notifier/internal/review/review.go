// Package review models Frigate's frigate/reviews MQTT messages and the
// logic deciding when a review item warrants a push notification.
package review

import (
	"encoding/json"
	"sync"
	"time"
)

// Message is one frigate/reviews MQTT payload.
type Message struct {
	Type   string `json:"type"` // "new", "update", "end"
	Before *Item  `json:"before"`
	After  *Item  `json:"after"`
}

// Item is a review segment's state.
type Item struct {
	ID        string   `json:"id"`
	Camera    string   `json:"camera"`
	StartTime float64  `json:"start_time"`
	EndTime   *float64 `json:"end_time"`
	Severity  string   `json:"severity"` // "alert" or "detection"
	Data      Data     `json:"data"`
}

// Data is the review item's detection metadata.
type Data struct {
	Detections []string `json:"detections"`
	Objects    []string `json:"objects"`
	Zones      []string `json:"zones"`
}

// Decode parses a frigate/reviews MQTT payload.
func Decode(raw []byte) (Message, error) {
	var m Message
	err := json.Unmarshal(raw, &m)
	return m, err
}

// IsAlertOnset reports whether this message represents a review item
// *becoming* an alert: a brand-new alert, or a detection upgraded to one.
// An update where it was already an alert is not an onset.
func (m Message) IsAlertOnset() bool {
	if m.After == nil || m.After.Severity != "alert" {
		return false
	}
	switch m.Type {
	case "new":
		return true
	case "update":
		return m.Before == nil || m.Before.Severity != "alert"
	default:
		return false
	}
}

// Deduper suppresses repeat notifications for the same review id within a TTL.
type Deduper struct {
	mu   sync.Mutex
	seen map[string]time.Time
	ttl  time.Duration
}

// NewDeduper returns a Deduper that suppresses a review id for ttl.
func NewDeduper(ttl time.Duration) *Deduper {
	return &Deduper{seen: map[string]time.Time{}, ttl: ttl}
}

// ShouldNotify records the id and reports whether it should notify now —
// true unless the same id was seen within the TTL. Expired entries are
// pruned opportunistically.
func (d *Deduper) ShouldNotify(reviewID string, now time.Time) bool {
	d.mu.Lock()
	defer d.mu.Unlock()
	for id, t := range d.seen {
		if now.Sub(t) > d.ttl {
			delete(d.seen, id)
		}
	}
	if last, ok := d.seen[reviewID]; ok && now.Sub(last) <= d.ttl {
		return false
	}
	d.seen[reviewID] = now
	return true
}
