package config

import "testing"

func setEnv(t *testing.T, kv map[string]string) {
	t.Helper()
	for k, v := range kv {
		t.Setenv(k, v)
	}
}

func requiredEnv() map[string]string {
	return map[string]string{
		"MQTT_BROKER":         "tcp://mosquitto:1883",
		"FRIGATE_URL":         "http://frigate:5000",
		"APNS_KEY_PATH":       "/keys/AuthKey.p8",
		"APNS_KEY_ID":         "ABC123",
		"APNS_TEAM_ID":        "TEAM456",
		"APNS_TOPIC":          "app.refrigate.Refrigate",
		"APNS_ENVIRONMENT":    "sandbox",
		"REGISTRATION_SECRET": "s3cret",
		"PUBLIC_URL":          "https://frig.example.com/notifier",
	}
}

func TestLoadAppliesDefaults(t *testing.T) {
	setEnv(t, requiredEnv())
	cfg, err := Load()
	if err != nil {
		t.Fatalf("Load: %v", err)
	}
	if cfg.MQTTTopic != "frigate/reviews" {
		t.Errorf("MQTTTopic default = %q", cfg.MQTTTopic)
	}
	if cfg.ListenAddr != ":8080" {
		t.Errorf("ListenAddr default = %q", cfg.ListenAddr)
	}
	if cfg.DBPath != "/data/notifier.db" {
		t.Errorf("DBPath default = %q", cfg.DBPath)
	}
}

func TestLoadFailsOnMissingRequired(t *testing.T) {
	env := requiredEnv()
	delete(env, "APNS_KEY_ID")
	setEnv(t, env)
	if _, err := Load(); err == nil {
		t.Fatal("Load should fail when APNS_KEY_ID is missing")
	}
}

func TestLoadRejectsBadEnvironment(t *testing.T) {
	env := requiredEnv()
	env["APNS_ENVIRONMENT"] = "staging"
	setEnv(t, env)
	if _, err := Load(); err == nil {
		t.Fatal("Load should reject APNS_ENVIRONMENT=staging")
	}
}
