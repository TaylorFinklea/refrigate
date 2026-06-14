package apns

import (
	"testing"

	"github.com/sideshow/apns2"
)

func TestClientForRoutesByEnvironment(t *testing.T) {
	c := &Client{
		sandbox:    &apns2.Client{},
		production: &apns2.Client{},
	}

	if c.clientFor("sandbox") != c.sandbox {
		t.Error("sandbox env must route to the sandbox gateway")
	}
	if c.clientFor("production") != c.production {
		t.Error("production env must route to the production gateway")
	}
	// Unknown/empty defaults to production (the dispatcher's BadDeviceToken
	// retry corrects a mis-routed token).
	if c.clientFor("") != c.production {
		t.Error("empty env must default to production")
	}
	if c.clientFor("garbage") != c.production {
		t.Error("unknown env must default to production")
	}
}
