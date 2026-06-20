package notify

import (
	"context"
	"errors"
	"log/slog"
	"sync"
	"time"

	"refrigate-notifier/internal/review"
)

// ReviewHandler processes a decoded Frigate review message.
type ReviewHandler interface {
	Handle(context.Context, review.Message, time.Time) bool
}

// WorkerPool moves snapshot fetch + APNs fan-out off the MQTT router goroutine.
type WorkerPool struct {
	handler ReviewHandler
	jobs    chan reviewJob

	ctx    context.Context
	cancel context.CancelFunc
	wg     sync.WaitGroup

	closeOnce sync.Once
	enqueueMu sync.Mutex
	closed    bool
}

type reviewJob struct {
	msg review.Message
	now time.Time
}

// NewWorkerPool starts workers that process at most queueSize buffered review
// messages. Enqueue is non-blocking, so the MQTT callback can return promptly.
func NewWorkerPool(handler ReviewHandler, workers, queueSize int) *WorkerPool {
	if workers < 1 {
		workers = 1
	}
	if queueSize < 1 {
		queueSize = 1
	}
	ctx, cancel := context.WithCancel(context.Background())
	p := &WorkerPool{
		handler: handler,
		jobs:    make(chan reviewJob, queueSize),
		ctx:     ctx,
		cancel:  cancel,
	}
	for i := 0; i < workers; i++ {
		p.wg.Add(1)
		go p.work()
	}
	return p
}

// Enqueue queues msg for asynchronous processing and returns false immediately
// when the bounded queue is full or shutting down.
func (p *WorkerPool) Enqueue(msg review.Message, now time.Time) bool {
	p.enqueueMu.Lock()
	defer p.enqueueMu.Unlock()
	if p.closed {
		return false
	}
	select {
	case <-p.ctx.Done():
		return false
	default:
	}
	select {
	case p.jobs <- reviewJob{msg: msg, now: now}:
		return true
	case <-p.ctx.Done():
		return false
	default:
		return false
	}
}

// Shutdown stops accepting work and waits for workers to drain queued/in-flight
// messages until ctx expires. If the bound expires, in-flight operations are
// cancelled through the worker context and ctx.Err is returned.
func (p *WorkerPool) Shutdown(ctx context.Context) error {
	p.closeOnce.Do(func() {
		p.enqueueMu.Lock()
		p.closed = true
		close(p.jobs)
		p.enqueueMu.Unlock()
	})
	done := make(chan struct{})
	go func() {
		p.wg.Wait()
		close(done)
	}()
	select {
	case <-done:
		p.cancel()
		return nil
	case <-ctx.Done():
		p.cancel()
		select {
		case <-done:
			return ctx.Err()
		case <-time.After(100 * time.Millisecond):
			return ctx.Err()
		}
	}
}

func (p *WorkerPool) work() {
	defer p.wg.Done()
	for job := range p.jobs {
		if ok := p.handler.Handle(p.ctx, job.msg, job.now); !ok {
			slog.Warn("notify: dispatch failed; review can be retried on re-publish")
		}
		if errors.Is(p.ctx.Err(), context.Canceled) {
			return
		}
	}
}
