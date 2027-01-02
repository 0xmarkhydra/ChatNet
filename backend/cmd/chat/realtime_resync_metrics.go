package main

import (
	"context"
	"log"
	"sync/atomic"
	"time"
)

// The two fixed counters describe server resync decisions, not client ACKs.
// No identifiers, payloads, or per-user metric series are retained.
type sseResyncCounters struct {
	initialResumeReset atomic.Uint64
	connectedTrim      atomic.Uint64
}

type sseResyncSnapshot struct {
	initialResumeReset uint64
	connectedTrim      uint64
}

func (m *sseResyncCounters) snapshot() sseResyncSnapshot {
	return sseResyncSnapshot{m.initialResumeReset.Load(), m.connectedTrim.Load()}
}

func (m *sseResyncCounters) report(ctx context.Context, ticks <-chan time.Time, emit func(sseResyncSnapshot)) {
	var previous sseResyncSnapshot
	flush := func() {
		next := m.snapshot()
		if next != previous {
			emit(next)
			previous = next
		}
	}
	for {
		select {
		case <-ctx.Done():
			flush()
			return
		case _, open := <-ticks:
			if !open {
				flush()
				return
			}
			flush()
		}
	}
}

func (m *sseResyncCounters) run(ctx context.Context) {
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	m.report(ctx, ticker.C, func(snapshot sseResyncSnapshot) {
		log.Printf("sse_resync_decisions_total reason=initial_resume_reset count=%d", snapshot.initialResumeReset)
		log.Printf("sse_resync_decisions_total reason=connected_trim count=%d", snapshot.connectedTrim)
	})
}
