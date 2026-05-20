// Package apns builds APNs notification payloads and sends them to Apple.
package apns

import "encoding/json"

// Notification is the notifier's view of one push, before APNs encoding.
type Notification struct {
	Title    string
	Body     string
	ReviewID string
	Camera   string
	EventID  string
	ImageURL string // empty when no snapshot is available
}

// BuildPayload encodes a Notification into the APNs JSON payload defined by
// the Phase 2 spec's contract.
func BuildPayload(n Notification) []byte {
	refrigate := map[string]string{
		"reviewId": n.ReviewID,
		"camera":   n.Camera,
		"eventId":  n.EventID,
	}
	if n.ImageURL != "" {
		refrigate["imageURL"] = n.ImageURL
	}
	payload := map[string]any{
		"aps": map[string]any{
			"alert": map[string]string{
				"title": n.Title,
				"body":  n.Body,
			},
			"sound":           "default",
			"mutable-content": 1,
			"category":        "FRIGATE_ALERT",
		},
		"refrigate": refrigate,
	}
	raw, _ := json.Marshal(payload)
	return raw
}
