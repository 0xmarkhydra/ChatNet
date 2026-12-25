package httpx

import (
	"encoding/hex"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"unicode/utf8"
)

func FuzzRequestIDLogSafety(f *testing.F) {
	for _, id := range []string{"", "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "ABCDEF0123456789ABCDEF0123456789", "\nFORGED LOG", "%00", "🧳"} {
		f.Add(id)
	}
	f.Fuzz(func(t *testing.T, id string) {
		if len(id) > 4096 {
			return
		}
		r := httptest.NewRequest(http.MethodGet, "/", nil)
		r.Header.Set("X-Request-ID", id)
		w := httptest.NewRecorder()
		var actual string
		RequestID(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			actual = r.Header.Get("X-Request-ID")
			w.WriteHeader(200)
		})).ServeHTTP(w, r)
		_, hexErr := hex.DecodeString(actual)
		if w.Code != 200 || len(actual) != 32 || hexErr != nil || w.Header().Get("X-Request-ID") != actual {
			t.Fatal("unsafe request ID")
		}
		_, err := hex.DecodeString(id)
		if len(id) == 32 && err == nil && actual != id {
			t.Fatal("valid trace ID changed")
		}
	})
}
func FuzzStrictJSONDocumentAndLimit(f *testing.F) {
	f.Add("fixture", uint8(0), uint8(0))
	f.Add("旅行", uint8(1), uint8(2))
	f.Add("", uint8(2), uint8(1))
	f.Fuzz(func(t *testing.T, name string, kindRaw, limitRaw uint8) {
		if len(name) > 4096 || !utf8.ValidString(name) {
			return
		}
		type bodyType struct {
			Name string `json:"name"`
		}
		base, err := json.Marshal(bodyType{Name: name})
		if err != nil {
			t.Fatal(err)
		}
		raw := string(base)
		kind := kindRaw % 4
		switch kind {
		case 1:
			raw += " \n\t"
		case 2:
			raw += "{}"
		case 3:
			raw = strings.TrimSuffix(raw, "}") + `,"unexpected":true}`
		}
		n := len(raw)
		limit := n
		switch limitRaw % 3 {
		case 1:
			limit = max(0, n-1)
		case 2:
			limit = n + 1
		}
		req := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(raw))
		var got bodyType
		ok := DecodeStrictJSON(http.MaxBytesReader(httptest.NewRecorder(), req.Body, int64(limit)), &got)
		want := (kind == 0 || kind == 1) && limit >= n
		if ok != want || ok && got.Name != name {
			t.Fatalf("document contract mismatch kind=%d limit=%d length=%d got=%v want=%v", kind, limit, n, ok, want)
		}
	})
}
