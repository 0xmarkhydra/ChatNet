package travel

import (
	"cmp"
	"slices"
	"time"
)

// Visit records the first verified visit to a distinct place.
type Visit struct {
	Code           string    `json:"code"`
	FirstVisitedAt time.Time `json:"firstVisitedAt"`
}

// VisitList returns a chronological list with code as a stable tie-breaker.
func VisitList(m map[string]time.Time) []Visit {
	out := make([]Visit, 0, len(m))
	for code, t := range m {
		out = append(out, Visit{Code: code, FirstVisitedAt: t})
	}
	slices.SortFunc(out, func(a, b Visit) int {
		if byTime := a.FirstVisitedAt.Compare(b.FirstVisitedAt); byTime != 0 {
			return byTime
		}
		return cmp.Compare(a.Code, b.Code)
	})
	return out
}

// RememberVisit records the earliest timestamp for a nonempty code in the caller's map.
func RememberVisit(m map[string]time.Time, code string, t time.Time) {
	if code == "" {
		return
	}
	if old, ok := m[code]; !ok || t.Before(old) {
		m[code] = t
	}
}
