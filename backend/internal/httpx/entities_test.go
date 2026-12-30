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
		query, accept string
		items         []row
		want          string
	}{
		{"", "", rows, `[{"id":2},{"id":1}]`},
		{"?format=entities-v1", "", rows, result},
		{"", "application/json; profile=entities-v1", rows, result},
		{"?format=entities-v1", "", nil, `{"has":{"users:friends":[]},"object":{"users":{}}}`},
		{"?format=entities-v1", "", []row{{1}, {1}}, ""},
	} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("GET", "/"+c.query, nil)
		r.Header.Set("Accept", c.accept)
		EntityList(w, r, "users", "friends", c.items, func(v row) int64 { return v.ID })
		if c.want == "" {
			if w.Code != 500 {
				t.Fatal(w.Code)
			}
		} else if w.Code != 200 || strings.TrimSpace(w.Body.String()) != c.want || w.Header().Get("Vary") != "Accept" {
			t.Fatal(w.Body.String())
		}
	}
}
