// Package frigate is a minimal authenticated client for fetching event
// snapshots from a Frigate server.
package frigate

import (
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"strings"
	"sync"
)

// Client fetches snapshots from Frigate, holding a JWT session cookie and
// re-logging-in when the cookie expires.
type Client struct {
	baseURL  string
	username string
	password string

	mu       sync.Mutex
	http     *http.Client
	loggedIn bool
}

// NewClient builds a Frigate client. Empty username/password means the
// configured URL needs no authentication.
func NewClient(baseURL, username, password string) *Client {
	jar, _ := cookiejar.New(nil)
	return &Client{
		baseURL:  strings.TrimRight(baseURL, "/"),
		username: username,
		password: password,
		http:     &http.Client{Jar: jar},
	}
}

// Snapshot fetches /api/events/<id>/snapshot.jpg. It logs in on demand and
// retries once if the session has expired (HTTP 401/403).
func (c *Client) Snapshot(eventID string) ([]byte, error) {
	data, status, err := c.fetchSnapshot(eventID)
	if err != nil {
		return nil, err
	}
	if status == http.StatusUnauthorized || status == http.StatusForbidden {
		if err := c.login(); err != nil {
			return nil, err
		}
		data, status, err = c.fetchSnapshot(eventID)
		if err != nil {
			return nil, err
		}
	}
	if status != http.StatusOK {
		return nil, fmt.Errorf("snapshot %s: HTTP %d", eventID, status)
	}
	return data, nil
}

func (c *Client) fetchSnapshot(eventID string) ([]byte, int, error) {
	c.mu.Lock()
	needLogin := !c.loggedIn && c.username != ""
	c.mu.Unlock()
	if needLogin {
		if err := c.login(); err != nil {
			return nil, 0, err
		}
	}

	url := fmt.Sprintf("%s/api/events/%s/snapshot.jpg", c.baseURL, eventID)
	resp, err := c.http.Get(url)
	if err != nil {
		return nil, 0, err
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, resp.StatusCode, err
	}
	return body, resp.StatusCode, nil
}

func (c *Client) login() error {
	if c.username == "" {
		return nil
	}
	body := strings.NewReader(fmt.Sprintf(
		`{"user":%q,"password":%q}`, c.username, c.password))
	resp, err := c.http.Post(c.baseURL+"/api/login", "application/json", body)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("frigate login: HTTP %d", resp.StatusCode)
	}
	c.mu.Lock()
	c.loggedIn = true
	c.mu.Unlock()
	return nil
}
