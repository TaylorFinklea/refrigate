// Package mqtt subscribes to a broker topic and hands raw payloads to a
// callback.
package mqtt

import (
	"fmt"
	"log/slog"
	"time"

	mqtt "github.com/eclipse/paho.mqtt.golang"
)

// Subscriber holds a live MQTT connection.
type Subscriber struct {
	client mqtt.Client
}

// buildOptions assembles the client options. A STABLE client id plus
// CleanSession(false) makes the session persistent: while the notifier is
// disconnected (a reconnect, an add-on update, a host reboot), the broker
// retains the QoS1 subscription and queues matching messages, then redelivers
// them on reconnect. A randomized id or a clean session would silently drop
// any alert published during that window — the worst failure mode for a
// security notifier.
func buildOptions(broker, username, password, clientID string) *mqtt.ClientOptions {
	opts := mqtt.NewClientOptions().
		AddBroker(broker).
		SetClientID(clientID).
		SetCleanSession(false).
		SetResumeSubs(true).
		SetAutoReconnect(true).
		SetConnectRetry(true).
		SetMaxReconnectInterval(30 * time.Second)
	if username != "" {
		opts.SetUsername(username)
		opts.SetPassword(password)
	}
	return opts
}

// Connect dials the broker and subscribes to topic. Every received payload is
// passed to handle. The connection auto-reconnects with a persistent session
// (see buildOptions). clientID must be stable across restarts.
func Connect(broker, username, password, clientID, topic string, handle func([]byte)) (*Subscriber, error) {
	opts := buildOptions(broker, username, password, clientID)
	opts.SetConnectionLostHandler(func(_ mqtt.Client, err error) {
		// Paho retries on its own; this just makes the drop visible so a
		// "pushes stopped arriving" report has something to grep.
		slog.Warn("mqtt: connection lost", "broker", broker, "err", err)
	})
	opts.SetOnConnectHandler(func(c mqtt.Client) {
		slog.Info("mqtt: connected", "broker", broker)
		if tok := c.Subscribe(topic, 1, func(_ mqtt.Client, m mqtt.Message) {
			handle(m.Payload())
		}); tok.Wait() && tok.Error() != nil {
			slog.Error("mqtt: subscribe failed", "topic", topic, "err", tok.Error())
		} else {
			slog.Info("mqtt: subscribed", "topic", topic)
		}
	})

	client := mqtt.NewClient(opts)
	if tok := client.Connect(); tok.Wait() && tok.Error() != nil {
		return nil, fmt.Errorf("mqtt connect: %w", tok.Error())
	}
	return &Subscriber{client: client}, nil
}

// Connected reports whether the MQTT link is currently up.
func (s *Subscriber) Connected() bool { return s.client.IsConnected() }

// Close disconnects from the broker.
func (s *Subscriber) Close() { s.client.Disconnect(250) }
