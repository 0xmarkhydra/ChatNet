package main

import (
	"context"
	"sync"
	"testing"
	"time"
)

func TestSSEResyncCountersConcurrent(t *testing.T) {
	var metrics sseResyncCounters
	var wg sync.WaitGroup
	for i := 0; i < 16; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for range 200 {
				metrics.initialResumeReset.Add(1)
				metrics.connectedTrim.Add(2)
			}
		}()
	}
	wg.Wait()
	if got := metrics.snapshot(); got != (sseResyncSnapshot{3200, 6400}) {
		t.Fatalf("unexpected exact counts: %+v", got)
	}
}

func TestSSEResyncReportingChangesAndStops(t *testing.T) {
	var metrics sseResyncCounters
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ticks := make(chan time.Time)
	emitted := make(chan sseResyncSnapshot, 4)
	done := make(chan struct{})
	go func() {
		defer close(done)
		metrics.report(ctx, ticks, func(s sseResyncSnapshot) { emitted <- s })
	}()
	tick := func() {
		t.Helper()
		select {
		case ticks <- time.Now():
		case <-time.After(time.Second):
			t.Fatal("reporter not processing ticks")
		}
	}
	tick() // zero counts should not emit.
	metrics.initialResumeReset.Add(2)
	tick()
	select {
	case got := <-emitted:
		if got != (sseResyncSnapshot{2, 0}) {
			t.Fatalf("first report: %+v", got)
		}
	case <-time.After(time.Second):
		t.Fatal("missing report")
	}
	tick() // unchanged counters should not emit another report.
	tick() // ensure the preceding tick has been processed.
	select {
	case got := <-emitted:
		t.Fatalf("unchanged counts emitted: %+v", got)
	default:
	}
	metrics.connectedTrim.Add(3)
	cancel()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("reporter did not stop")
	}
	select {
	case got := <-emitted:
		if got != (sseResyncSnapshot{2, 3}) {
			t.Fatalf("final report: %+v", got)
		}
	default:
		t.Fatal("missing final report")
	}
}
