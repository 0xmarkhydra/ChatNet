package httpx

import (
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestRequestID(t *testing.T) {
	for _, input := range []string{"", "secret\nforged", strings.Repeat("z", 32), strings.Repeat("a", 32)} {
		t.Run(input, func(t *testing.T) {
			var forwarded string
			handler := RequestID(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
				forwarded = r.Header.Get("X-Request-ID")
			}))
			request := httptest.NewRequest(http.MethodGet, "/", nil)
			request.Header.Set("X-Request-ID", input)
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if _, err := hex.DecodeString(forwarded); err != nil || len(forwarded) != 32 {
				t.Fatalf("invalid request ID %q", forwarded)
			}
			if response.Header().Get("X-Request-ID") != forwarded {
				t.Fatal("response and forwarded request IDs differ")
			}
			if (input == strings.Repeat("a", 32)) != (forwarded == input) {
				t.Fatal("unexpected request ID reuse")
			}
		})
	}
}

func TestCORSPreflight(t *testing.T) {
	for _, method := range []string{http.MethodPut, http.MethodDelete, http.MethodPost} {
		t.Run(method, func(t *testing.T) {
			called := false
			handler := CORS(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
				called = true
			}))
			request := httptest.NewRequest(http.MethodOptions, "/api/push/subscription", nil)
			request.Header.Set("Origin", "https://chat.example.com")
			request.Header.Set("Access-Control-Request-Method", method)
			request.Header.Set("Access-Control-Request-Headers", "authorization,content-type,idempotency-key,if-none-match")
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if called || response.Code != http.StatusNoContent {
				t.Fatalf("preflight reached handler or failed: called=%v status=%d", called, response.Code)
			}
			if !strings.Contains(strings.ToLower(response.Header().Get("Access-Control-Allow-Headers")), "if-none-match") || !strings.Contains(response.Header().Get("Access-Control-Expose-Headers"), "ETag") || !strings.Contains(response.Header().Get("Access-Control-Expose-Headers"), "X-Offline-Expires-At") {
				t.Fatal("missing offline cache CORS headers")
			}
			if !strings.Contains(strings.ToLower(response.Header().Get("Access-Control-Allow-Headers")), "idempotency-key") {
				t.Fatal("missing Idempotency-Key preflight allowance")
			}
			if !strings.Contains(response.Header().Get("Access-Control-Allow-Methods"), method) {
				t.Fatalf("missing allowed method %s", method)
			}
		})
	}
}

func TestDecodeStrictJSON(t *testing.T) {
	type request struct {
		Name string `json:"name"`
	}
	for _, tc := range []struct {
		name, body string
		limit      int64
		ok         bool
	}{
		{"one document", `{"name":"group"}`, 128, true},
		{"trailing whitespace", "{\"name\":\"group\"}\t \n", 128, true},
		{"unknown field", `{"name":"group","unexpected":true}`, 128, false},
		{"empty input", "", 128, false},
		{"incomplete document", `{"name":`, 128, false},
		{"second document", `{"name":"group"}{}`, 128, false},
		{"body at limit", `{"name":"group"}`, 16, true},
		{"body above limit", `{"name":"group"}`, 15, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			body := func() io.Reader {
				req := httptest.NewRequest(http.MethodPut, "/", strings.NewReader(tc.body))
				return http.MaxBytesReader(httptest.NewRecorder(), req.Body, tc.limit)
			}
			var legacy, got request
			d := json.NewDecoder(body())
			d.DisallowUnknownFields()
			legacyOK := d.Decode(&legacy) == nil && d.Decode(new(any)) == io.EOF

			if ok := DecodeStrictJSON(body(), &got); ok != tc.ok || ok != legacyOK || got != legacy {
				t.Fatalf("got decode %t %+v; legacy %t %+v; expected acceptance %t", ok, got, legacyOK, legacy, tc.ok)
			}
		})
	}
}

func TestJSONResponseDataContract(t *testing.T) {
	type snapshot struct {
		Version int64    `json:"version"`
		Title   string   `json:"title"`
		Items   []string `json:"items"`
	}
	for _, tc := range []struct {
		name   string
		status int
		value  snapshot
		items  string
	}{
		{"null list", http.StatusOK, snapshot{9223372036854775807, "Đà Nẵng 🧳", nil}, "null"},
		{"empty list", http.StatusOK, snapshot{9223372036854775807, "京都", []string{}}, "[]"},
		{"ordered list", http.StatusCreated, snapshot{9223372036854775807, "여행\n日記", []string{"Vé", "旅行", "Vé"}}, `["Vé","旅行","Vé"]`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			w := httptest.NewRecorder()
			JSON(w, tc.status, tc.value)
			if w.Code != tc.status || w.Header().Get("Content-Type") != "application/json" {
				t.Fatalf("unexpected response: %d %q", w.Code, w.Header().Get("Content-Type"))
			}
			var fields map[string]json.RawMessage
			d := json.NewDecoder(w.Body)
			if err := d.Decode(&fields); err != nil {
				t.Fatal(err)
			}
			if d.Decode(new(any)) != io.EOF || len(fields) != 3 ||
				string(fields["version"]) != "9223372036854775807" || string(fields["items"]) != tc.items {
				t.Fatalf("snapshot shape or exact values changed: %v", fields)
			}
			var title string
			if err := json.Unmarshal(fields["title"], &title); err != nil || title != tc.value.Title {
				t.Fatalf("title changed: %q (%v)", title, err)
			}
		})
	}
	for _, tc := range []struct {
		name    string
		status  int
		message string
	}{
		{"conflict", http.StatusConflict, "Danh sách đã thay đổi; tải lại"},
		{"unavailable", http.StatusServiceUnavailable, "Try again later"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			w := httptest.NewRecorder()
			Error(w, tc.status, tc.message)
			if w.Code != tc.status || w.Header().Get("Content-Type") != "application/json" {
				t.Fatalf("unexpected error response: %d %q", w.Code, w.Header().Get("Content-Type"))
			}
			var body map[string]string
			d := json.NewDecoder(w.Body)
			if err := d.Decode(&body); err != nil {
				t.Fatal(err)
			}
			if d.Decode(new(any)) != io.EOF || len(body) != 1 || body["error"] != tc.message {
				t.Fatalf("error contract changed: %v", body)
			}
		})
	}
}
