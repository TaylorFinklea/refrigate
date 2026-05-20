// Command refrigate-notifier bridges Frigate review alerts to APNs pushes.
package main

import (
	"log/slog"
	"net/http"
	"os"
	"time"

	"refrigate-notifier/internal/apns"
	"refrigate-notifier/internal/config"
	"refrigate-notifier/internal/frigate"
	"refrigate-notifier/internal/httpapi"
	"refrigate-notifier/internal/mqtt"
	"refrigate-notifier/internal/notify"
	"refrigate-notifier/internal/review"
	"refrigate-notifier/internal/snapshot"
	"refrigate-notifier/internal/store"
)

func main() {
	cfg, err := config.Load()
	if err != nil {
		slog.Error("config", "err", err)
		os.Exit(1)
	}

	deviceStore, err := store.Open(cfg.DBPath)
	if err != nil {
		slog.Error("open store", "err", err)
		os.Exit(1)
	}
	defer deviceStore.Close()

	apnsClient, err := apns.NewClient(cfg.APNSKeyPath, cfg.APNSKeyID, cfg.APNSTeamID, cfg.APNSTopic)
	if err != nil {
		slog.Error("apns client", "err", err)
		os.Exit(1)
	}

	frigateClient := frigate.NewClient(cfg.FrigateURL, cfg.FrigateUsername, cfg.FrigatePassword)
	snapshots := snapshot.NewCache(10 * time.Minute)
	dispatcher := notify.New(
		frigateClient, apnsClient, deviceStore, snapshots,
		cfg.PublicURL, review.NewDeduper(time.Hour),
	)

	sub, err := mqtt.Connect(cfg.MQTTBroker, cfg.MQTTUsername, cfg.MQTTPassword, cfg.MQTTTopic,
		func(payload []byte) {
			msg, err := review.Decode(payload)
			if err != nil {
				slog.Warn("decode review message", "err", err)
				return
			}
			dispatcher.Handle(msg, time.Now())
		})
	if err != nil {
		slog.Error("mqtt connect", "err", err)
		os.Exit(1)
	}
	defer sub.Close()

	mux := httpapi.NewServer(deviceStore, snapshots, cfg.RegistrationSecret)
	slog.Info("refrigate-notifier listening", "addr", cfg.ListenAddr)
	if err := http.ListenAndServe(cfg.ListenAddr, mux); err != nil {
		slog.Error("http server", "err", err)
		os.Exit(1)
	}
}
