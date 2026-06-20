package notify

import (
	"context"
	"sync"
	"testing"
	"time"

	"refrigate-notifier/internal/review"
)

type blockingReviewHandler struct {
	started chan struct{}
	unblock chan struct{}

	mu      sync.Mutex
	handled int
}

func newBlockingReviewHandler() *blockingReviewHandler {
	return &blockingReviewHandler{
		started: make(chan struct{}, 1),
		unblock: make(chan struct{}),
	}
}

func (h *blockingReviewHandler) Handle(ctx context.Context, _ review.Message, _ time.Time) bool {
	select {
	case h.started <- struct{}{}:
	default:
	}
	select {
	case <-h.unblock:
	case <-ctx.Done():
		return false
	}
	h.mu.Lock()
	h.handled++
	h.mu.Unlock()
	return true
}

func (h *blockingReviewHandler) count() int {
	h.mu.Lock()
	defer h.mu.Unlock()
	return h.handled
}

func TestWorkerPoolEnqueueIsBoundedAndShutdownDrains(t *testing.T) {
	handler := newBlockingReviewHandler()
	pool := NewWorkerPool(handler, 1, 1)

	if !pool.Enqueue(review.Message{Type: "new"}, time.Unix(1_000_000, 0)) {
		t.Fatal("first enqueue should start the worker")
	}
	select {
	case <-handler.started:
	case <-time.After(time.Second):
		t.Fatal("worker did not start handling first message")
	}
	if !pool.Enqueue(review.Message{Type: "new"}, time.Unix(1_000_001, 0)) {
		t.Fatal("second enqueue should fit in the bounded buffer")
	}
	if pool.Enqueue(review.Message{Type: "new"}, time.Unix(1_000_002, 0)) {
		t.Fatal("third enqueue should be rejected instead of blocking the MQTT callback")
	}

	close(handler.unblock)
	shutdownCtx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	if err := pool.Shutdown(shutdownCtx); err != nil {
		t.Fatalf("Shutdown should drain queued work: %v", err)
	}
	if got := handler.count(); got != 2 {
		t.Fatalf("handled = %d, want the in-flight and queued messages drained", got)
	}
}
