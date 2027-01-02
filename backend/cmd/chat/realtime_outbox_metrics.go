package main

import (
	"context"
	"log"
	"sync/atomic"
	"time"

	"chatnet/internal/observability"
)

// These are process-local observation counters, not a durable queue census.
// Confirmed row age changes only at commit. Failed attempt age is sampled
// only when a row was selected; it is not a live or durable queue age.
type outboxDrainCounters struct {
	committed           atomic.Uint64
	lockBusy            atomic.Uint64
	empty               atomic.Uint64
	failed              atomic.Uint64
	lastCommittedAgeMS  atomic.Int64
	selectedFailures    atomic.Uint64
	lastFailedHeadAgeMS atomic.Int64
}

type outboxDrainSnapshot struct {
	committed, lockBusy, empty, failed uint64
	lastCommittedAgeMS                 int64
	selectedFailures                   uint64
	lastFailedHeadAgeMS                int64
}

func (m *outboxDrainCounters) recordCommitted(createdAt, now time.Time) {
	m.lastCommittedAgeMS.Store(max(0, now.Sub(createdAt).Milliseconds()))
	m.committed.Add(1)
}

func (m *outboxDrainCounters) recordFailedHead(createdAt, now time.Time) {
	m.lastFailedHeadAgeMS.Store(max(0, now.Sub(createdAt).Milliseconds()))
	m.selectedFailures.Add(1)
}

func (m *outboxDrainCounters) snapshot() outboxDrainSnapshot {
	return outboxDrainSnapshot{
		m.committed.Load(), m.lockBusy.Load(), m.empty.Load(), m.failed.Load(), m.lastCommittedAgeMS.Load(), m.selectedFailures.Load(), m.lastFailedHeadAgeMS.Load(),
	}
}

func (m *outboxDrainCounters) report(ctx context.Context, ticks <-chan time.Time, emit func(outboxDrainSnapshot)) {
	observability.ReportChanges(ctx, ticks, false, m.snapshot, emit)
}

func (m *outboxDrainCounters) run(ctx context.Context) {
	ticker := time.NewTicker(time.Minute)
	defer ticker.Stop()
	m.report(ctx, ticker.C, func(s outboxDrainSnapshot) {
		log.Printf("realtime_outbox confirmed_committed_total=%d lock_busy_total=%d empty_total=%d failed_total=%d last_confirmed_row_age_ms=%d selected_failure_total=%d last_selected_failure_row_age_ms=%d", s.committed, s.lockBusy, s.empty, s.failed, s.lastCommittedAgeMS, s.selectedFailures, s.lastFailedHeadAgeMS)
	})
}
