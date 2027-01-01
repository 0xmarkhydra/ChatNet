package travel

import (
	"fmt"
	"testing"
	"time"
)

var benchmarkBadgeResult []Badge

func BenchmarkBadgeProgress(b *testing.B) {
	for _, n := range []int{0, 1, 10, 25, 100, 200} {
		b.Run(fmt.Sprintf("countries_%d", n), func(b *testing.B) {
			base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
			countries := make([]Visit, n)
			east := []string{"JP", "KR", "TW", "CN", "MN", "HK", "KP", "MO"}
			for i := range countries {
				code := fmt.Sprintf("synthetic-%03d", i)
				if i < len(east) {
					code = east[i]
				}
				countries[i] = Visit{Code: code, FirstVisitedAt: base.Add(time.Duration((i*37)%max(n, 1)) * time.Hour)}
			}
			provinces := make([]Visit, min(n, 34))
			for i := range provinces {
				provinces[i] = Visit{Code: fmt.Sprint(i), FirstVisitedAt: base.Add(time.Duration(len(provinces)-i) * time.Hour)}
			}
			food := make([]time.Time, min(n, 15))
			for i := range food {
				food[i] = base.Add(time.Duration(i) * time.Hour)
			}
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				benchmarkBadgeResult = BadgeProgress(provinces, countries, food)
			}
		})
	}
}
