package travel

import (
	"fmt"
	"testing"
	"time"
)

var benchmarkVisitsResult []Visit

func BenchmarkVisitList(b *testing.B) {
	for _, n := range []int{0, 1, 34, 200} {
		b.Run(fmt.Sprintf("visits_%d", n), func(b *testing.B) {
			base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
			visits := make(map[string]time.Time, n)
			for i := 0; i < n; i++ {
				visits[fmt.Sprintf("synthetic-%03d", i)] = base.Add(time.Duration(i%max(1, n/4)) * time.Hour)
			}
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				benchmarkVisitsResult = VisitList(visits)
			}
		})
	}
}
