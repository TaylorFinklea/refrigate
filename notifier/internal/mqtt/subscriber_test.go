package mqtt

import (
	"testing"
	"time"
)

func TestBuildOptionsUsesPersistentSession(t *testing.T) {
	opts := buildOptions("tcp://broker:1883", "", "", "refrigate-notifier")

	if opts.CleanSession {
		t.Error("CleanSession must be false so the broker queues QoS1 alerts while the notifier is reconnecting; a clean session drops them")
	}
	if opts.ClientID != "refrigate-notifier" {
		t.Errorf("ClientID = %q, want a stable id (a randomized id starts a fresh session every restart, losing the queued alerts)", opts.ClientID)
	}
	if !opts.AutoReconnect {
		t.Error("AutoReconnect must be true")
	}
	if opts.MaxReconnectInterval <= 0 || opts.MaxReconnectInterval > time.Minute {
		t.Errorf("MaxReconnectInterval = %v, want a bounded (<=1m) value so recovery isn't slow", opts.MaxReconnectInterval)
	}
}

func TestBuildOptionsSetsCredentialsWhenProvided(t *testing.T) {
	opts := buildOptions("tcp://broker:1883", "user", "pass", "id")

	if opts.Username != "user" || opts.Password != "pass" {
		t.Errorf("credentials not set: user=%q pass=%q", opts.Username, opts.Password)
	}
}

func TestBuildOptionsOmitsEmptyCredentials(t *testing.T) {
	opts := buildOptions("tcp://broker:1883", "", "", "id")

	if opts.Username != "" || opts.Password != "" {
		t.Errorf("expected no credentials, got user=%q pass=%q", opts.Username, opts.Password)
	}
}
