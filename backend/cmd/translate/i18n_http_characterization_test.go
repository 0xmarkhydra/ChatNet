package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync/atomic"
	"testing"
)

func TestUIBundleHTTPCharacterization(t *testing.T) {
	var calls atomic.Int32
	requests := make(chan map[string]json.RawMessage, 2)
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		var payload map[string]json.RawMessage
		_ = json.NewDecoder(r.Body).Decode(&payload)
		requests <- payload
		_ = json.NewEncoder(w).Encode(map[string]string{"output_text": "{\"button\":\"Send\",\"extra\":\"ignore\"}"})
	}))
	defer upstream.Close()
	s := &server{ai: openAIProvider{
		apiKey: "fixture", baseURL: upstream.URL, model: "fixture", apiStyle: "responses",
		authHeader: "Authorization", authScheme: "Bearer", client: upstream.Client(),
	}}

	check := func(input string, code int, style string, want map[string]string) {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, "/api/i18n/bundle", strings.NewReader(input))
		w := httptest.NewRecorder()
		s.translateUIBundle(w, r)
		if w.Code != code || w.Header().Get("Cache-Control") != "no-store" || w.Header().Get("X-ChatNet-AI-Style") != style {
			t.Fatalf("unexpected status/headers: %d, %v, %s", w.Code, w.Header(), w.Body.String())
		}
		if want != nil {
			var response uiBundleResponse
			if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil {
				t.Fatal(err)
			}
			if len(response.Messages) != len(want) {
				t.Fatalf("unexpected keys: %v", response.Messages)
			}
			for key, value := range want {
				if response.Messages[key] != value {
					t.Fatalf("key %q = %q, want %q", key, response.Messages[key], value)
				}
			}
		}
	}

	check("{\"locale\":\"en\",\"version\":\"v1\",\"messages\":{\"button\":\"Gui\"},\"unknown\":true}", 400, "", nil)
	check("{\"locale\":\"vi\",\"version\":\"v1\",\"messages\":{\"button\":\"Gui\"}}", 200, "", map[string]string{"button": "Gui"})
	if calls.Load() != 0 {
		t.Fatal("invalid and source-locale bundles must not call the provider")
	}
	check("{\"locale\":\" EN \",\"version\":\"v1\",\"messages\":{\"button\":\"Gui\",\"cancel\":\"Huy\"}}", 200, "responses", map[string]string{"button": "Send", "cancel": "Huy"})
	if calls.Load() != 1 {
		t.Fatalf("provider calls=%d, want 1", calls.Load())
	}
	payload := <-requests
	if string(payload["max_output_tokens"]) != "5000" || !strings.Contains(string(payload["instructions"]), "English") {
		t.Fatalf("provider payload changed: %v", payload)
	}
}
