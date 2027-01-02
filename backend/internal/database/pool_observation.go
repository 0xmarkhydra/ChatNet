package database

import (
	"context"
	"log"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// poolObservation is a process-local sample, not a database-wide census or
// request latency histogram. All fields come from pgxpool's local counters.
type poolObservation struct {
	acquired, idle, constructing, total, max               int32
	acquireCount, emptyCount, canceledCount, acquireMicros int64
}

func observePool(pool *pgxpool.Pool) poolObservation {
	s := pool.Stat()
	return poolObservation{
		acquired: s.AcquiredConns(), idle: s.IdleConns(), constructing: s.ConstructingConns(),
		total: s.TotalConns(), max: s.MaxConns(), acquireCount: s.AcquireCount(),
		emptyCount: s.EmptyAcquireCount(), canceledCount: s.CanceledAcquireCount(),
		acquireMicros: s.AcquireDuration().Microseconds(),
	}
}

func reportPoolObservations(ctx context.Context, ticks <-chan time.Time, sample func() poolObservation, emit func(poolObservation)) {
	var previous poolObservation
	var emitted bool
	flush := func() {
		current := sample()
		if !emitted || current != previous {
			emit(current)
			previous = current
			emitted = true
		}
	}
	for {
		select {
		case <-ctx.Done():
			flush()
			return
		case _, open := <-ticks:
			flush()
			if !open {
				return
			}
		}
	}
}

// ObservePool reports changed process-local pool statistics once per minute
// and at graceful shutdown. It performs no SQL or connection acquisition.
func ObservePool(service string, pool *pgxpool.Pool) func(context.Context) {
	return func(ctx context.Context) {
		ticker := time.NewTicker(time.Minute)
		defer ticker.Stop()
		reportPoolObservations(ctx, ticker.C, func() poolObservation { return observePool(pool) }, func(s poolObservation) {
			log.Printf("postgres_pool service=%s acquired=%d idle=%d constructing=%d total=%d max=%d acquire_success_total=%d empty_acquire_success_total=%d canceled_acquire_total=%d acquire_duration_us_total=%d", service, s.acquired, s.idle, s.constructing, s.total, s.max, s.acquireCount, s.emptyCount, s.canceledCount, s.acquireMicros)
		})
	}
}
