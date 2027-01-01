package httpx

import (
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestEntityList(t *testing.T) {
	type row struct {
		ID int64 `json:"id"`
	}
	rows := []row{{2}, {1}}
	const result = `{"has":{"users:friends":[2,1]},"object":{"users":{"1":{"id":1},"2":{"id":2}}}}`
	for _, c := range []struct {
		items []row
		want  string
	}{
		{rows, result},
		{nil, `{"has":{"users:friends":[]},"object":{"users":{}}}`},
		{[]row{{1}, {1}}, ""},
		{[]row{{0}}, ""},
		{[]row{{-1}}, ""},
		{[]row{{1 << 53}}, ""},
	} {
		w := httptest.NewRecorder()
		EntityList(w, "users", "friends", c.items, func(v row) int64 { return v.ID })
		if c.want == "" {
			if w.Code != 500 || strings.TrimSpace(w.Body.String()) != `{"error":"invalid entity list"}` || w.Header().Get("Cache-Control") != "private, no-store" {
				t.Fatalf("invalid entity list response: %d %s", w.Code, w.Body.String())
			}
		} else if w.Code != 200 || strings.TrimSpace(w.Body.String()) != c.want || w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal(w.Body.String())
		}
	}
}

// Synthetic projected rows exercise the existing entity envelope without
// database, credentials or application-specific data.
type entityFixtureRow struct {
	ID          int64     `json:"id"`
	Username    string    `json:"username"`
	DisplayName string    `json:"displayName"`
	Online      bool      `json:"online"`
	UpdatedAt   time.Time `json:"updatedAt"`
}

func entityFixtureRows(n int) []entityFixtureRow {
	rows := make([]entityFixtureRow, n)
	for i := range rows {
		rows[i] = entityFixtureRow{
			ID:          int64(n - i),
			Username:    fmt.Sprintf("fixture-%d", i),
			DisplayName: fmt.Sprintf("Bạn <mẫu> %d", i),
			Online:      i%2 == 0,
			UpdatedAt:   time.Date(2026, 1, 1, 0, 0, i%60, 0, time.UTC),
		}
	}
	return rows
}

func TestEntityListWireCompatibility(t *testing.T) {
	for _, count := range []int{0, 1, 100, 1000} {
		t.Run(fmt.Sprint(count), func(t *testing.T) {
			rows := entityFixtureRows(count)
			if count > 0 {
				rows[count-1].ID = 1<<53 - 1
			}
			ids := make([]int64, 0, count)
			objects := make(map[int64]entityFixtureRow, count)
			for _, row := range rows {
				ids = append(ids, row.ID)
				objects[row.ID] = row
			}
			legacy := map[string]any{
				"has":    map[string][]int64{"users:fixtures": ids},
				"object": map[string]map[int64]entityFixtureRow{"users": objects},
			}
			want, err := json.Marshal(legacy)
			if err != nil {
				t.Fatal(err)
			}
			w := httptest.NewRecorder()
			EntityList(w, "users", "fixtures", rows, func(v entityFixtureRow) int64 { return v.ID })
			if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" ||
				w.Header().Get("Content-Type") != "application/json" ||
				w.Body.String() != string(want)+"\n" {
				t.Fatalf("wire mismatch for %d projected rows", count)
			}
		})
	}
}

func BenchmarkEntityListEnvelope(b *testing.B) {
	for _, count := range []int{0, 1, 100, 1000} {
		b.Run(fmt.Sprint(count), func(b *testing.B) {
			rows := entityFixtureRows(count)
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				w := httptest.NewRecorder()
				EntityList(w, "users", "fixtures", rows, func(v entityFixtureRow) int64 { return v.ID })
				if w.Code != 200 || w.Body.Len() == 0 {
					b.Fatal("expected entity envelope")
				}
			}
		})
	}
}
