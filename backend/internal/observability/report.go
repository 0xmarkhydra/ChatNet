package observability

import (
	"context"
	"time"
)

// ReportChanges emits comparable snapshots only when changed, on the supplied
// ticks and once at shutdown. includeInitial also emits the initial zero value.
func ReportChanges[T comparable](ctx context.Context, ticks <-chan time.Time, includeInitial bool, sample func() T, emit func(T)) {
	var previous T
	flush := func() {
		current := sample()
		if includeInitial || current != previous {
			emit(current)
			previous = current
			includeInitial = false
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
