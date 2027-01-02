package main

import (
	"context"
	"sync"
	"testing"
	"time"
)

func TestOutboxDrainCountersConcurrent(t *testing.T) {
	var m outboxDrainCounters
	now := time.Unix(100, 0)
	var wg sync.WaitGroup
	for range 8 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for range 100 {
				m.recordCommitted(now.Add(-time.Second), now)
				m.recordFailedHead(now.Add(-2*time.Second), now)
				m.lockBusy.Add(1)
				m.empty.Add(2)
				m.failed.Add(3)
			}
		}()
	}
	wg.Wait()
	want := outboxDrainSnapshot{committed: 800, lockBusy: 800, empty: 1600, failed: 2400, lastCommittedAgeMS: 1000, selectedFailures: 800, lastFailedHeadAgeMS: 2000}
	if got := m.snapshot(); got != want {
		t.Fatalf("counter mismatch: %+v", got)
	}
	m.recordCommitted(now.Add(time.Second), now)
	if got := m.snapshot(); got.committed != 801 || got.lastCommittedAgeMS != 0 || got.selectedFailures != 800 || got.lastFailedHeadAgeMS != 2000 {
		t.Fatalf("clock skew not clamped: %+v", got)
	}
}

func TestOutboxFailedHeadAgeClampsClockSkew(t *testing.T) {
	var m outboxDrainCounters
	now := time.Unix(100, 0)
	m.recordFailedHead(now.Add(time.Second), now)
	if got := m.snapshot(); got.selectedFailures != 1 || got.lastFailedHeadAgeMS != 0 || got.committed != 0 || got.lastCommittedAgeMS != 0 {
		t.Fatalf("unexpected sampled failure: %+v", got)
	}
}

func TestOutboxDrainReportingChangedAndStops(t *testing.T) {
	var m outboxDrainCounters
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ticks := make(chan time.Time)
	emitted := make(chan outboxDrainSnapshot, 4)
	done := make(chan struct{})
	go func() { defer close(done); m.report(ctx, ticks, func(s outboxDrainSnapshot) { emitted <- s }) }()
	tick := func() {
		t.Helper()
		select {
		case ticks <- time.Now():
		case <-time.After(time.Second):
			t.Fatal("reporter stalled")
		}
	}
	tick()
	m.lockBusy.Add(2)
	tick()
	select {
	case got := <-emitted:
		if got.lockBusy != 2 {
			t.Fatalf("unexpected initial report: %+v", got)
		}
	case <-time.After(time.Second):
		t.Fatal("report missing")
	}
	tick()
	tick()
	select {
	case got := <-emitted:
		t.Fatalf("unchanged report: %+v", got)
	default:
	}
	m.empty.Add(3)
	cancel()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("reporter did not stop")
	}
	select {
	case got := <-emitted:
		if got.lockBusy != 2 || got.empty != 3 {
			t.Fatalf("unexpected final report: %+v", got)
		}
	default:
		t.Fatal("final report missing")
	}
}
