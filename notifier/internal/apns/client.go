package apns

import (
	"context"
	"fmt"
	"time"

	"github.com/sideshow/apns2"
	"github.com/sideshow/apns2/token"
)

// SendResult is what Apple returned for one push: the HTTP status, the
// APNs-assigned message id (for log correlation), and the rejection reason
// text when the status was non-2xx.
type SendResult struct {
	StatusCode int
	ApnsID     string
	Reason     string
}

// SendOptions carries per-push APNs headers. CollapseID (apns-collapse-id)
// makes a re-sent alert for the same review replace the prior one instead of
// stacking a duplicate; Expiration (apns-expiration) lets APNs discard an
// alert that's no longer worth delivering (a zero value means store-and-forward
// with Apple's default retention).
type SendOptions struct {
	CollapseID string
	Expiration time.Time
}

// Client sends push payloads to Apple. One Client serves both APNs
// environments — each Send is routed by the device's own environment.
type Client struct {
	topic      string
	sandbox    *apns2.Client
	production *apns2.Client
}

// NewClient builds an APNs token-auth client from a .p8 key.
func NewClient(keyPath, keyID, teamID, topic string) (*Client, error) {
	authKey, err := token.AuthKeyFromFile(keyPath)
	if err != nil {
		return nil, fmt.Errorf("load APNs key: %w", err)
	}
	tok := &token.Token{AuthKey: authKey, KeyID: keyID, TeamID: teamID}
	return &Client{
		topic:      topic,
		sandbox:    apns2.NewTokenClient(tok).Development(),
		production: apns2.NewTokenClient(tok).Production(),
	}, nil
}

// Send pushes payload to one device token on the given environment
// ("sandbox" or "production") and returns Apple's full response (status,
// apns-id, reason) so the dispatcher can react and log meaningfully.
// The context is used to abort an in-flight push during shutdown.
// clientFor selects the APNs gateway for an environment. Unknown/empty
// defaults to production — the conservative choice (a production token sent to
// sandbox is the case the dispatcher's BadDeviceToken retry corrects).
func (c *Client) clientFor(environment string) *apns2.Client {
	if environment == "sandbox" {
		return c.sandbox
	}
	return c.production
}

func (c *Client) Send(ctx context.Context, deviceToken, environment string, payload []byte, opts SendOptions) (SendResult, error) {
	client := c.clientFor(environment)
	notification := &apns2.Notification{
		DeviceToken: deviceToken,
		Topic:       c.topic,
		Payload:     payload,
		CollapseID:  opts.CollapseID,
	}
	if !opts.Expiration.IsZero() {
		notification.Expiration = opts.Expiration
	}
	res, err := client.PushWithContext(ctx, notification)
	if err != nil {
		return SendResult{}, err
	}
	return SendResult{
		StatusCode: res.StatusCode,
		ApnsID:     res.ApnsID,
		Reason:     res.Reason,
	}, nil
}
