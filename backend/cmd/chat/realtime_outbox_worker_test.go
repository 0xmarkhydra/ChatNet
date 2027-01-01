package main

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"
)

func TestRealtimeOutboxBackoffResetsAndCaps(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ticks := make(chan time.Time, 1)
	ticks <- time.Now()
	failure := errors.New("temporary fixture failure")
	var delays []time.Duration
	calls := 0
	drain := func(work context.Context) (bool, error) {
		calls++
		if _, ok := work.Deadline(); !ok {
			t.Fatal("drain did not receive a deadline")
		}
		if calls == 6 {
			return false, nil // A successful idle drain resets the outage backoff.
		}
		return false, failure
	}
	wait := func(_ context.Context, delay time.Duration) bool {
		delays = append(delays, delay)
		if len(delays) == 6 {
			cancel()
			return false
		}
		return true
	}
	runRealtimeOutboxLoop(ctx, drain, ticks, wait)
	want := []time.Duration{250 * time.Millisecond, 500 * time.Millisecond, time.Second, 2 * time.Second, 2 * time.Second, 250 * time.Millisecond}
	if calls != 7 || !slices.Equal(delays, want) {
		t.Fatalf("calls=%d delays=%v, want 7 and %v", calls, delays, want)
	}
}

func TestRealtimeOutboxNormalBatchAndShutdown(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ticks := make(chan time.Time, 1)
	ticks <- time.Now()
	calls := 0
	var prior context.Context
	drain := func(work context.Context) (bool, error) {
		if prior != nil && prior.Err() == nil {
			t.Fatal("previous work context was not cancelled")
		}
		prior = work
		calls++
		if calls == 101 {
			cancel()
			return false, nil
		}
		return true, nil
	}
	runRealtimeOutboxLoop(ctx, drain, ticks, func(context.Context, time.Duration) bool {
		t.Fatal("healthy drain must not enter failure backoff")
		return false
	})
	if calls != 101 || len(ticks) != 0 {
		t.Fatalf("normal batch did not wait for the next poll: calls=%d ticks=%d", calls, len(ticks))
	}
}

func TestRealtimeOutboxRetryWaitStopsOnCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if waitRealtimeOutboxRetry(ctx, time.Hour) {
		t.Fatal("cancelled worker must stop waiting")
	}
}

func TestRealtimeOutboxJitterBounds(t *testing.T) {
	for _, delay := range []time.Duration{250 * time.Millisecond, 500 * time.Millisecond, time.Second, 2 * time.Second} {
		lower := max(realtimeOutboxPollInterval, delay/2)
		for i := 0; i < 100; i++ {
			if got := jitterRealtimeOutboxDelay(delay); got < lower || got > delay {
				t.Fatalf("delay=%s, jitter=%s outside [%s,%s]", delay, got, lower, delay)
			}
		}
	}
}

func TestRealtimeOutboxMinuteOfFailedDrains(t *testing.T) {
	for _, tc := range []struct {
		name string
		wait func(time.Duration) time.Duration
		want int
	}{
		{"longest", func(delay time.Duration) time.Duration { return delay }, 33},
		{"shortest", func(delay time.Duration) time.Duration { return max(realtimeOutboxPollInterval, delay/2) }, 62},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			calls := 0
			var elapsed time.Duration
			runRealtimeOutboxLoop(ctx, func(context.Context) (bool, error) {
				calls++
				return false, errors.New("fixture outage")
			}, nil, func(_ context.Context, delay time.Duration) bool {
				elapsed += tc.wait(delay)
				if elapsed >= time.Minute {
					cancel()
					return false
				}
				return true
			})
			if calls != tc.want {
				t.Fatalf("virtual minute: calls=%d, want %d", calls, tc.want)
			}
		})
	}
}
