package apns

import (
	"fmt"

	"github.com/sideshow/apns2"
	"github.com/sideshow/apns2/token"
)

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
// ("sandbox" or "production"). It returns the APNs HTTP status code.
func (c *Client) Send(deviceToken, environment string, payload []byte) (int, error) {
	client := c.production
	if environment == "sandbox" {
		client = c.sandbox
	}
	res, err := client.Push(&apns2.Notification{
		DeviceToken: deviceToken,
		Topic:       c.topic,
		Payload:     payload,
	})
	if err != nil {
		return 0, err
	}
	return res.StatusCode, nil
}
