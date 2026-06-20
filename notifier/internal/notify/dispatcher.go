// Package notify turns a Frigate alert into APNs pushes to every device.
package notify

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"time"

	"refrigate-notifier/internal/apns"
	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

// SnapshotFetcher fetches an event snapshot JPEG from Frigate.
type SnapshotFetcher interface {
	Snapshot(ctx context.Context, eventID string) ([]byte, error)
}

// Pusher sends an APNs payload to one device token.
type Pusher interface {
	Send(ctx context.Context, deviceToken, environment string, payload []byte, opts apns.SendOptions) (apns.SendResult, error)
}

// snapshotFetchTimeout bounds the Frigate snapshot fetch so a slow/unreachable
// Frigate can't stall the whole alert (the push goes out text-only instead).
const snapshotFetchTimeout = 5 * time.Second

// DeviceStore lists and prunes registered devices.
type DeviceStore interface {
	All() ([]store.Device, error)
	Delete(token string) error
	UpdateEnvironment(token, environment string) error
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

// Handle processes one decoded review message. It returns true when no retry is
// needed for this message (non-alert, duplicate, or successfully dispatched).
func (d *Dispatcher) Handle(ctx context.Context, msg review.Message, now time.Time) bool {
	if !msg.IsAlertOnset() {
		return true
	}
	item := msg.After
	if !d.deduper.Begin(item.ID, now) {
		return true
	}
	success := false
	defer func() { d.deduper.Complete(item.ID, now, success) }()

	imageURL := d.cacheSnapshot(ctx, item, now)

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
		return false
	}

	// Collapse a re-sent alert for the same review onto the prior one, and let
	// APNs drop it if it's still undelivered an hour later (a stale alert that
	// can't reach a long-offline phone isn't worth resurfacing).
	opts := apns.SendOptions{CollapseID: item.ID, Expiration: now.Add(time.Hour)}

	// Fan out concurrently so one slow gateway doesn't serialize delivery to
	// the other devices (latency-to-banner is the whole point of an alert).
	var wg sync.WaitGroup
	results := make(chan bool, len(devices))
	for _, dev := range devices {
		wg.Add(1)
		go func(dev store.Device) {
			defer wg.Done()
			results <- d.send(ctx, dev, payload, opts, item.ID)
		}(dev)
	}
	wg.Wait()
	close(results)
	success = true
	for ok := range results {
		if !ok {
			success = false
		}
	}
	return success
}

// send pushes a payload to one device, retrying once against the opposite
// environment if Apple reports BadDeviceToken (which means the token was
// issued by the other gateway than what we recorded).
func (d *Dispatcher) send(ctx context.Context, dev store.Device, payload []byte, opts apns.SendOptions, reviewID string) bool {
	res, err := d.pusher.Send(ctx, dev.Token, dev.Environment, payload, opts)
	if err != nil {
		slog.Error("notify: push transport failed",
			"token", short(dev.Token), "env", dev.Environment, "review", reviewID, "err", err)
		return false
	}
	switch res.StatusCode {
	case 200:
		slog.Info("notify: pushed",
			"token", short(dev.Token), "env", dev.Environment, "review", reviewID, "apns_id", res.ApnsID)
		return true
	case 410: // Unregistered — Apple says drop this token.
		slog.Info("notify: token unregistered, deleting",
			"token", short(dev.Token), "env", dev.Environment, "apns_id", res.ApnsID, "reason", res.Reason)
		if err := d.devices.Delete(dev.Token); err != nil {
			slog.Error("notify: prune token", "err", err)
		}
		return true
	case 400:
		// BadDeviceToken usually means the token was issued for the other
		// environment than what we stored. Retry against the opposite
		// gateway; on success, persist the correction.
		if res.Reason != "BadDeviceToken" {
			slog.Warn("notify: push rejected",
				"token", short(dev.Token), "env", dev.Environment, "review", reviewID,
				"status", res.StatusCode, "apns_id", res.ApnsID, "reason", res.Reason)
			return false
		}
		other := otherEnv(dev.Environment)
		retry, err := d.pusher.Send(ctx, dev.Token, other, payload, opts)
		if err != nil || retry.StatusCode != 200 {
			slog.Warn("notify: push BadDeviceToken on both environments, deleting",
				"token", short(dev.Token), "first_env", dev.Environment, "second_env", other,
				"first_apns_id", res.ApnsID, "second_status", retry.StatusCode, "second_reason", retry.Reason, "err", err)
			if err := d.devices.Delete(dev.Token); err != nil {
				slog.Error("notify: prune token", "err", err)
			}
			return err == nil
		}
		slog.Info("notify: corrected device environment",
			"token", short(dev.Token), "was", dev.Environment, "now", other, "apns_id", retry.ApnsID)
		if err := d.devices.UpdateEnvironment(dev.Token, other); err != nil {
			slog.Warn("notify: persist env correction", "token", short(dev.Token), "err", err)
		}
		return true
	default:
		slog.Warn("notify: push rejected",
			"token", short(dev.Token), "env", dev.Environment, "review", reviewID,
			"status", res.StatusCode, "apns_id", res.ApnsID, "reason", res.Reason)
		return false
	}
}

func otherEnv(env string) string {
	if env == "sandbox" {
		return "production"
	}
	return "sandbox"
}

// cacheSnapshot fetches the first detection's snapshot, caches it, and returns
// the tokenized public URL — or "" when there's nothing to show.
func (d *Dispatcher) cacheSnapshot(ctx context.Context, item *review.Item, now time.Time) string {
	if len(item.Data.Detections) == 0 {
		return ""
	}
	fetchCtx, cancel := context.WithTimeout(ctx, snapshotFetchTimeout)
	defer cancel()
	data, err := d.frigate.Snapshot(fetchCtx, item.Data.Detections[0])
	if err != nil {
		slog.Warn("notify: snapshot fetch failed", "review", item.ID, "err", err)
		return ""
	}
	nonce, ok := d.snapshots.Store(item.ID, data, now)
	if !ok {
		return ""
	}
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
