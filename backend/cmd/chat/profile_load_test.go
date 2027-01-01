package main

import (
	"bytes"
	"fmt"
	"runtime"
	"slices"
	"sync"
	"testing"
	"time"
)

// The existing owned-schema fixture exercises real SQL and in-process HTTP
// handlers without network load, external providers, or live accounts.
func TestProfileReadBoundedLoadIntegration(t *testing.T) {
	f := newProfileFriendVolumeFixture(t, 100, 0)
	const requests = 120
	for _, self := range []bool{false, true} {
		f.check(t, self)
	}
	want := [2][]byte{f.get(false).Body.Bytes(), f.get(true).Body.Bytes()}

	for _, workers := range []int{1, 4, 8} {
		t.Run(fmt.Sprintf("workers_%d", workers), func(t *testing.T) {
			latencies := make([]int64, requests)
			valid := make([]bool, requests)
			f.trace.queries.Store(0)
			var before, after runtime.MemStats
			runtime.ReadMemStats(&before)
			start := time.Now()
			var wg sync.WaitGroup
			for worker := range workers {
				wg.Add(1)
				go func() {
					defer wg.Done()
					for i := worker; i < requests; i += workers {
						begin := time.Now()
						w := f.get(i%2 == 1)
						latencies[i] = time.Since(begin).Nanoseconds()
						valid[i] = w.Code == 200 &&
							w.Header().Get("Cache-Control") == "no-store" &&
							bytes.Equal(w.Body.Bytes(), want[i%2])
					}
				}()
			}
			wg.Wait()
			elapsed := time.Since(start)
			runtime.ReadMemStats(&after)
			for i, ok := range valid {
				if !ok {
					t.Fatalf("profile result differed at request %d", i)
				}
			}
			queries := f.trace.queries.Load()
			if queries <= 0 || queries > requests*3 {
				t.Fatalf("unexpected SQL count: %d for %d requests", queries, requests)
			}
			if f.db.Stat().AcquiredConns() != 0 {
				t.Fatal("database connection still borrowed")
			}
			slices.Sort(latencies)
			percentile := func(p int) time.Duration {
				return time.Duration(latencies[(p*requests+99)/100-1])
			}
			// Report observations rather than hardware-dependent pass thresholds.
			t.Logf("requests=%d workers=%d elapsed=%s rps=%.2f p50=%s p95=%s p99=%s sql_per_request=%.2f alloc_bytes_per_request=%.0f",
				requests, workers, elapsed, requests/elapsed.Seconds(), percentile(50), percentile(95), percentile(99),
				float64(queries)/requests, float64(after.TotalAlloc-before.TotalAlloc)/requests)
		})
	}
}
