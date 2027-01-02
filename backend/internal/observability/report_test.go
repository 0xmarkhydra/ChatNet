package observability

import (
	"context"
	"slices"
	"testing"
	"time"
)

func TestReportChangesTickAndClose(t *testing.T) {
	for _, tc := range []struct {
		name    string
		initial bool
		want    []int
	}{{"suppress_zero", false, []int{2, 0, 3}}, {"include_zero", true, []int{0, 2, 0, 3}}} {
		t.Run(tc.name, func(t *testing.T) {
			snapshots := []int{0, 0, 2, 2, 0, 3}
			ticks := make(chan time.Time, len(snapshots)-1)
			for range len(snapshots) - 1 {
				ticks <- time.Time{}
			}
			close(ticks)
			count := 0
			var got []int
			ReportChanges(context.Background(), ticks, tc.initial, func() int { v := snapshots[count]; count++; return v }, func(v int) { got = append(got, v) })
			if count != len(snapshots) || !slices.Equal(got, tc.want) {
				t.Fatalf("count=%d got=%v want=%v", count, got, tc.want)
			}
		})
	}
}

func TestReportChangesCancellation(t *testing.T) {
	for _, tc := range []struct {
		name    string
		initial bool
		value   int
		want    []int
	}{{"zero_suppressed", false, 0, nil}, {"zero_emitted", true, 0, []int{0}}, {"changed_emitted", false, 7, []int{7}}} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			cancel()
			count := 0
			var got []int
			ReportChanges(ctx, nil, tc.initial, func() int { count++; return tc.value }, func(v int) { got = append(got, v) })
			if count != 1 || !slices.Equal(got, tc.want) {
				t.Fatalf("count=%d got=%v want=%v", count, got, tc.want)
			}
		})
	}
}
func TestReportChangesShutdownAfterTick(t *testing.T) {
	for _, tc := range []struct {
		name  string
		final int
		want  []int
	}{
		{"unchanged", 2, []int{2}},
		{"changed", 7, []int{2, 7}},
		{"reset_to_zero", 0, []int{2, 0}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			ticks := make(chan time.Time, 1)
			ticks <- time.Time{}
			count := 0
			var got []int
			ReportChanges(ctx, ticks, false, func() int {
				count++
				if count == 1 {
					cancel()
					return 2
				}
				return tc.final
			}, func(v int) { got = append(got, v) })
			if count != 2 || !slices.Equal(got, tc.want) {
				t.Fatalf("count=%d got=%v want=%v", count, got, tc.want)
			}
		})
	}
}
