package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestScheduledJSONRequestBoundary(t *testing.T) {
	const valid = `{"text":"hello","sendAt":"2026-11-20T09:00:00+07:00","clientId":"schedule-1","channelId":12}`
	const invalid = "invalid scheduled message request"
	padded := func(size int) string {
		const start = `{"text":"`
		const end = `"}`
		return start + strings.Repeat("a", size-len(start)-len(end)) + end
	}
	for _, tc := range []struct {
		name, body, message string
		status              int
	}{
		{"valid", valid, "", http.StatusOK},
		{"trailing whitespace", valid + "\n\t ", "", http.StatusOK},
		{"exact body limit", padded(32 << 10), "", http.StatusOK},
		{"over body limit", padded((32 << 10) + 1), "scheduled message request is too large", http.StatusRequestEntityTooLarge},
		{"unknown field", `{"text":"hello","unexpected":true}`, invalid, http.StatusBadRequest},
		{"invalid timestamp", `{"sendAt":"not-a-date"}`, invalid, http.StatusBadRequest},
		{"truncated input", `{"text":`, invalid, http.StatusBadRequest},
		{"trailing JSON", valid + `{}`, invalid, http.StatusBadRequest},
	} {
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(tc.body))
			rec := httptest.NewRecorder()
			var input scheduleMessageInput
			if ok := scheduledJSON(rec, req, &input); ok != (tc.status == http.StatusOK) {
				t.Fatalf("decoded = %v, HTTP %d: %s", ok, rec.Code, rec.Body.String())
			}
			if rec.Code != tc.status {
				t.Fatalf("HTTP %d, want %d", rec.Code, tc.status)
			}
			if tc.message != "" {
				var payload struct {
					Error string `json:"error"`
				}
				if err := json.Unmarshal(rec.Body.Bytes(), &payload); err != nil || payload.Error != tc.message {
					t.Fatalf("response = %q, error = %v; want %q", rec.Body.String(), err, tc.message)
				}
			}
			if tc.name == "valid" {
				wantTime := time.Date(2026, 11, 20, 2, 0, 0, 0, time.UTC)
				if input.Text != "hello" || input.ClientID != "schedule-1" || input.Channel != 12 || !input.SendAt.Equal(wantTime) {
					t.Fatalf("decoded unexpected input: %+v", input)
				}
			}
		})
	}
}
