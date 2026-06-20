// Command refrigate-notifier bridges Frigate review alerts to APNs pushes.
package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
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

	// Root lifecycle context cancelled on SIGINT/SIGTERM; shutdown below stops
	// ingestion and gives HTTP plus alert workers bounded drain windows.
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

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
	// SQLite-backed + a 24h TTL so a push opened hours later (overnight, after
	// an add-on update) still resolves its thumbnail; the store caps the table.
	snapshots := snapshot.NewCache(deviceStore, 24*time.Hour)
	dispatcher := notify.New(
		frigateClient, apnsClient, deviceStore, snapshots,
		cfg.PublicURL, review.NewDeduper(time.Hour),
	)
	workers := notify.NewWorkerPool(dispatcher, 4, 64)

	sub, err := mqtt.Connect(cfg.MQTTBroker, cfg.MQTTUsername, cfg.MQTTPassword, cfg.MQTTClientID, cfg.MQTTTopic,
		func(payload []byte) {
			msg, err := review.Decode(payload)
			if err != nil {
				slog.Warn("decode review message", "err", err)
				return
			}
			if !workers.Enqueue(msg, time.Now()) {
				slog.Warn("notify: review queue full; dropping message")
			}
		})
	if err != nil {
		slog.Error("mqtt connect", "err", err)
		os.Exit(1)
	}

	mux := httpapi.NewServer(deviceStore, snapshots, cfg.RegistrationSecret, sub)
	srv := &http.Server{
		Addr:              cfg.ListenAddr,
		Handler:           mux,
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		// WriteTimeout is generous so /snapshot can finish streaming a
		// JPEG over a slow uplink without being truncated.
		WriteTimeout: 30 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	serverErr := make(chan error, 1)
	go func() {
		slog.Info("refrigate-notifier listening", "addr", cfg.ListenAddr)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			serverErr <- err
		}
		close(serverErr)
	}()

	select {
	case <-ctx.Done():
		slog.Info("shutdown signal received, draining")
	case err := <-serverErr:
		slog.Error("http server", "err", err)
		os.Exit(1)
	}

	sub.Close()

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		slog.Error("http shutdown", "err", err)
	}

	workerShutdownCtx, cancelWorkers := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancelWorkers()
	if err := workers.Shutdown(workerShutdownCtx); err != nil {
		slog.Error("notify worker shutdown", "err", err)
	}
	slog.Info("refrigate-notifier exited cleanly")
}
