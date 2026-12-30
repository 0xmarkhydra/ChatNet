package httpx

import (
	"net/http/httptest"
	"strings"
	"testing"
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
		{[]row{{1 << 53}}, ""},
	} {
		w := httptest.NewRecorder()
		EntityList(w, "users", "friends", c.items, func(v row) int64 { return v.ID })
		if c.want == "" {
			if w.Code != 500 {
				t.Fatal(w.Code)
			}
		} else if w.Code != 200 || strings.TrimSpace(w.Body.String()) != c.want || w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal(w.Body.String())
		}
	}
}
