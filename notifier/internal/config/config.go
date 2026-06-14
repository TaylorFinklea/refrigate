// Package config loads the notifier's settings from environment variables.
package config

import (
	"fmt"
	"os"
)

// Config holds every notifier setting.
type Config struct {
	MQTTBroker   string
	MQTTUsername string
	MQTTPassword string
	MQTTTopic    string
	MQTTClientID string

	FrigateURL      string
	FrigateUsername string
	FrigatePassword string

	APNSKeyPath string
	APNSKeyID   string
	APNSTeamID  string
	APNSTopic   string

	RegistrationSecret string
	PublicURL          string
	ListenAddr         string
	DBPath             string
}

// Load reads the configuration from the environment, applies defaults, and
// validates required fields.
func Load() (Config, error) {
	c := Config{
		MQTTBroker:         os.Getenv("MQTT_BROKER"),
		MQTTUsername:       os.Getenv("MQTT_USERNAME"),
		MQTTPassword:       os.Getenv("MQTT_PASSWORD"),
		MQTTTopic:          envOr("MQTT_TOPIC", "frigate/reviews"),
		MQTTClientID:       envOr("MQTT_CLIENT_ID", "refrigate-notifier"),
		FrigateURL:         os.Getenv("FRIGATE_URL"),
		FrigateUsername:    os.Getenv("FRIGATE_USERNAME"),
		FrigatePassword:    os.Getenv("FRIGATE_PASSWORD"),
		APNSKeyPath:        os.Getenv("APNS_KEY_PATH"),
		APNSKeyID:          os.Getenv("APNS_KEY_ID"),
		APNSTeamID:         os.Getenv("APNS_TEAM_ID"),
		APNSTopic:          os.Getenv("APNS_TOPIC"),
		RegistrationSecret: os.Getenv("REGISTRATION_SECRET"),
		PublicURL:          os.Getenv("PUBLIC_URL"),
		ListenAddr:         envOr("LISTEN_ADDR", ":8080"),
		DBPath:             envOr("DB_PATH", "/data/notifier.db"),
	}

	required := map[string]string{
		"MQTT_BROKER":         c.MQTTBroker,
		"FRIGATE_URL":         c.FrigateURL,
		"APNS_KEY_PATH":       c.APNSKeyPath,
		"APNS_KEY_ID":         c.APNSKeyID,
		"APNS_TEAM_ID":        c.APNSTeamID,
		"APNS_TOPIC":          c.APNSTopic,
		"REGISTRATION_SECRET": c.RegistrationSecret,
		"PUBLIC_URL":          c.PublicURL,
	}
	for name, value := range required {
		if value == "" {
			return Config{}, fmt.Errorf("required env var %s is not set", name)
		}
	}
	return c, nil
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
