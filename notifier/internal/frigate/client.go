// Package frigate is a minimal authenticated client for fetching event
// snapshots from a Frigate server.
package frigate

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"strings"
	"sync"
	"time"

	"golang.org/x/sync/singleflight"
)

// maxSnapshotBytes caps an upstream snapshot at 5 MiB so a misconfigured
// Frigate (e.g. serving a multi-megabyte error page) can't OOM the notifier.
const maxSnapshotBytes = 5 << 20

// Client fetches snapshots from Frigate, holding a JWT session cookie and
// re-logging-in when the cookie expires.
type Client struct {
	baseURL  string
	username string
	password string

	mu       sync.Mutex
	http     *http.Client
	loggedIn bool
	loginSF  singleflight.Group
}

// NewClient builds a Frigate client. Empty username/password means the
// configured URL needs no authentication.
func NewClient(baseURL, username, password string) *Client {
	jar, _ := cookiejar.New(nil)
	return &Client{
		baseURL:  strings.TrimRight(baseURL, "/"),
		username: username,
		password: password,
		// 15s is enough headroom for a 1080p snapshot over a healthy LAN
		// and short enough that a stalled Frigate can't wedge MQTT
		// callback processing for minutes at a time.
		http: &http.Client{Jar: jar, Timeout: 15 * time.Second},
	}
}

// Snapshot fetches /api/events/<id>/snapshot.jpg. It logs in on demand and
// retries once if the session has expired (HTTP 401/403). The context is
// honored on the underlying HTTP request so a shutting-down notifier can
// abort in-flight fetches instead of waiting out the full client Timeout.
func (c *Client) Snapshot(ctx context.Context, eventID string) ([]byte, error) {
	data, status, err := c.fetchSnapshot(ctx, eventID)
	if err != nil {
		return nil, err
	}
	if status == http.StatusUnauthorized || status == http.StatusForbidden {
		if err := c.login(ctx); err != nil {
			return nil, err
		}
		data, status, err = c.fetchSnapshot(ctx, eventID)
		if err != nil {
			return nil, err
		}
	}
	if status != http.StatusOK {
		return nil, fmt.Errorf("snapshot %s: HTTP %d", eventID, status)
	}
	return data, nil
}

func (c *Client) fetchSnapshot(ctx context.Context, eventID string) ([]byte, int, error) {
	c.mu.Lock()
	needLogin := !c.loggedIn && c.username != ""
	c.mu.Unlock()
	if needLogin {
		if err := c.login(ctx); err != nil {
			return nil, 0, err
		}
	}

	// PathEscape on the eventID so a slash or special character in the
	// (untrusted) Frigate event ID can't pivot the request to a different
	// API path.
	endpoint := fmt.Sprintf("%s/api/events/%s/snapshot.jpg", c.baseURL, url.PathEscape(eventID))
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, 0, err
	}
	resp, err := c.http.Do(req)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()
	// LimitReader caps memory at maxSnapshotBytes+1 so we can detect (and
	// reject) bodies that exceed the cap rather than silently truncating.
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxSnapshotBytes+1))
	if err != nil {
		return nil, resp.StatusCode, err
	}
	if len(body) > maxSnapshotBytes {
		return nil, resp.StatusCode, fmt.Errorf("snapshot %s: body exceeds %d bytes", eventID, maxSnapshotBytes)
	}
	return body, resp.StatusCode, nil
}

// login obtains a fresh JWT cookie. singleflight collapses concurrent calls
// so an alert burst doesn't fan into N parallel logins.
func (c *Client) login(ctx context.Context) error {
	if c.username == "" {
		return nil
	}
	_, err, _ := c.loginSF.Do("login", func() (any, error) {
		// JSON-encode the body so passwords with quotes, backslashes, or
		// non-ASCII characters are escaped correctly. `%q` is for Go
		// source-literal formatting, not JSON strings — they happen to
		// overlap for ASCII without quotes and diverge otherwise.
		creds, err := json.Marshal(struct {
			User     string `json:"user"`
			Password string `json:"password"`
		}{c.username, c.password})
		if err != nil {
			return nil, err
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.baseURL+"/api/login", bytes.NewReader(creds))
		if err != nil {
			return nil, err
		}
		req.Header.Set("Content-Type", "application/json")
		resp, err := c.http.Do(req)
		if err != nil {
			return nil, err
		}
		defer resp.Body.Close()
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			return nil, fmt.Errorf("frigate login: HTTP %d", resp.StatusCode)
		}
		c.mu.Lock()
		c.loggedIn = true
		c.mu.Unlock()
		return nil, nil
	})
	return err
}
