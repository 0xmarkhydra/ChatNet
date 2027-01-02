package redisx

import (
	"context"
	"log"
	"time"

	"github.com/redis/go-redis/v9"
)

// Connection-pool counters, not application-cache hit/miss statistics.
type poolObservation struct {
	hits, misses, timeouts, total, idle, stale uint32
}

func observePool(client *redis.Client) poolObservation {
	s := client.PoolStats()
	return poolObservation{hits: s.Hits, misses: s.Misses, timeouts: s.Timeouts, total: s.TotalConns, idle: s.IdleConns, stale: s.StaleConns}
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

// ObservePool samples local connection-pool stats without issuing Redis
// commands, and skips a disabled optional cache. Role distinguishes Chat's
// blocking stream reader from its regular connection pool.
func ObservePool(service, role string, client *redis.Client) func(context.Context) {
	return func(ctx context.Context) {
		if client == nil {
			return
		}
		ticker := time.NewTicker(time.Minute)
		defer ticker.Stop()
		reportPoolObservations(ctx, ticker.C, func() poolObservation { return observePool(client) }, func(s poolObservation) {
			log.Printf("redis_pool service=%s role=%s pool_hit_total=%d pool_miss_total=%d pool_timeout_total=%d total=%d idle=%d stale_total=%d", service, role, s.hits, s.misses, s.timeouts, s.total, s.idle, s.stale)
		})
	}
}
