// Package notify turns a Frigate alert into APNs pushes to every device.
package notify

import (
	"fmt"
	"log/slog"
	"strings"
	"time"

	"refrigate-notifier/internal/apns"
	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

// SnapshotFetcher fetches an event snapshot JPEG from Frigate.
type SnapshotFetcher interface {
	Snapshot(eventID string) ([]byte, error)
}

// Pusher sends an APNs payload to one device token.
type Pusher interface {
	Send(deviceToken, environment string, payload []byte) (int, error)
}

// DeviceStore lists and prunes registered devices.
type DeviceStore interface {
	All() ([]store.Device, error)
	Delete(token string) error
}

// Dispatcher handles review messages: on an alert onset it fetches the
// snapshot, caches it, and pushes to every registered device.
type Dispatcher struct {
	frigate   SnapshotFetcher
	pusher    Pusher
	devices   DeviceStore
	snapshots *snapshot.Cache
	publicURL string
	deduper   *review.Deduper
}

// New wires a Dispatcher.
func New(frigate SnapshotFetcher, pusher Pusher, devices DeviceStore,
	snapshots *snapshot.Cache, publicURL string, deduper *review.Deduper) *Dispatcher {
	return &Dispatcher{
		frigate:   frigate,
		pusher:    pusher,
		devices:   devices,
		snapshots: snapshots,
		publicURL: strings.TrimRight(publicURL, "/"),
		deduper:   deduper,
	}
}

// Handle processes one decoded review message.
func (d *Dispatcher) Handle(msg review.Message, now time.Time) {
	if !msg.IsAlertOnset() {
		return
	}
	item := msg.After
	if !d.deduper.ShouldNotify(item.ID, now) {
		return
	}

	imageURL := d.cacheSnapshot(item, now)

	notif := apns.Notification{
		Title:    fmt.Sprintf("%s — %s", titleCase(firstOr(item.Data.Objects, "Motion")), prettyCamera(item.Camera)),
		Body:     body(item),
		ReviewID: item.ID,
		Camera:   item.Camera,
		EventID:  firstOr(item.Data.Detections, ""),
		ImageURL: imageURL,
	}
	payload := apns.BuildPayload(notif)

	devices, err := d.devices.All()
	if err != nil {
		slog.Error("notify: list devices", "err", err)
		return
	}
	for _, dev := range devices {
		status, err := d.pusher.Send(dev.Token, dev.Environment, payload)
		if err != nil {
			slog.Error("notify: push failed", "token", short(dev.Token), "err", err)
			continue
		}
		if status == 410 { // Unregistered — Apple says drop this token.
			if err := d.devices.Delete(dev.Token); err != nil {
				slog.Error("notify: prune token", "err", err)
			}
		}
	}
}

// cacheSnapshot fetches the first detection's snapshot, caches it, and returns
// the tokenized public URL — or "" when there's nothing to show.
func (d *Dispatcher) cacheSnapshot(item *review.Item, now time.Time) string {
	if len(item.Data.Detections) == 0 {
		return ""
	}
	data, err := d.frigate.Snapshot(item.Data.Detections[0])
	if err != nil {
		slog.Warn("notify: snapshot fetch failed", "review", item.ID, "err", err)
		return ""
	}
	nonce := d.snapshots.Store(item.ID, data, now)
	return fmt.Sprintf("%s/snapshot/%s?t=%s", d.publicURL, item.ID, nonce)
}

func body(item *review.Item) string {
	objects := strings.Join(item.Data.Objects, ", ")
	if objects == "" {
		objects = "motion"
	}
	if len(item.Data.Zones) > 0 {
		return fmt.Sprintf("%s in %s", objects, strings.Join(item.Data.Zones, ", "))
	}
	return objects
}

func firstOr(xs []string, fallback string) string {
	if len(xs) > 0 {
		return xs[0]
	}
	return fallback
}

func titleCase(s string) string {
	if s == "" {
		return s
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// prettyCamera mirrors the iOS app's Camera.displayName: underscores/hyphens
// to spaces, each word title-cased.
func prettyCamera(name string) string {
	words := strings.FieldsFunc(name, func(r rune) bool { return r == '_' || r == '-' })
	for i, w := range words {
		words[i] = titleCase(w)
	}
	return strings.Join(words, " ")
}

func short(token string) string {
	if len(token) <= 8 {
		return token
	}
	return token[:8] + "…"
}
