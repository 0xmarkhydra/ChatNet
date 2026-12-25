package main

import (
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/gorilla/websocket"
)

func TestGeminiDiagnosticDoesNotExposeProviderBody(t *testing.T) {
	const private = "SENSITIVE_FIXTURE_5792_TRANSCRIPT"
	cases := []struct{ name, status, wantStatus, wantReason string }{
		{"quota", "RESOURCE_EXHAUSTED", "RESOURCE_EXHAUSTED", "provider quota or rate limit"},
		{"permission", "PERMISSION_DENIED", "PERMISSION_DENIED", "provider rejected credentials or request"},
		{"unauthenticated", "UNAUTHENTICATED", "UNAUTHENTICATED", "provider rejected credentials or request"},
		{"invalid", "INVALID_ARGUMENT", "INVALID_ARGUMENT", "provider rejected request"},
		{"precondition", "FAILED_PRECONDITION", "FAILED_PRECONDITION", "provider rejected request"},
		{"range", "OUT_OF_RANGE", "OUT_OF_RANGE", "provider rejected request"},
		{"unavailable", "UNAVAILABLE", "UNAVAILABLE", "provider returned error"},
		{"unknown", "UNKNOWN", "UNKNOWN", "provider returned error"},
		{"cancelled", "CANCELLED", "CANCELLED", "provider returned error"},
		{"deadline", "DEADLINE_EXCEEDED", "DEADLINE_EXCEEDED", "provider returned error"},
		{"missing", "NOT_FOUND", "NOT_FOUND", "provider returned error"},
		{"exists", "ALREADY_EXISTS", "ALREADY_EXISTS", "provider returned error"},
		{"aborted", "ABORTED", "ABORTED", "provider returned error"},
		{"unimplemented", "UNIMPLEMENTED", "UNIMPLEMENTED", "provider returned error"},
		{"internal", "INTERNAL", "INTERNAL", "provider returned error"},
		{"dataLoss", "DATA_LOSS", "DATA_LOSS", "provider returned error"},
		{"successNotError", "OK", "UNKNOWN", "provider returned error"},
		{"wrongCase", "unavailable", "UNKNOWN", "provider returned error"},
		{"injectedStatus", "UNAVAILABLE\n" + private, "UNKNOWN", "provider returned error"},
		{"credentialStatus", private, "UNKNOWN", "provider returned error"},
		{"empty", "", "UNKNOWN", "provider returned error"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			raw, _ := json.Marshal(map[string]any{"error": map[string]any{"status": tc.status, "message": private + " https://example.invalid/?q=" + private}})
			status, reason := parseGeminiLiveError(raw)
			if strings.Contains(status, private) || strings.Contains(reason, private) {
				t.Fatal("provider-supplied content escaped diagnostic filtering")
			}
			if status != tc.wantStatus || reason != tc.wantReason {
				t.Fatalf("unexpected diagnostic category: %s", tc.name)
			}
		})
	}
	for _, malformed := range []string{"{", `{"error":{"status":"RESOURCE_EXHAUSTED","message":{}}}`} {
		if status, reason := parseGeminiLiveError([]byte(malformed)); status != "UNKNOWN" || reason != "malformed response" {
			t.Fatal("malformed body did not get a fixed diagnostic")
		}
	}
	for _, tc := range []struct {
		err  error
		want string
	}{
		{nil, ""},
		{&websocket.CloseError{Code: 1008, Text: private}, "websocket close code=1008"},
		{errors.New(private), "internal"},
	} {
		got := safeTranslationError(tc.err)
		if strings.Contains(got, private) || got != tc.want {
			t.Fatal("unsafe translation diagnostic")
		}
	}
}

func FuzzGeminiDiagnosticFixedCodes(f *testing.F) {
	for _, raw := range [][]byte{
		[]byte("{"),
		[]byte(`{"error":{"status":"RESOURCE_EXHAUSTED","message":"fixture-only"}}`),
		[]byte(`{"error":{"status":"PERMISSION_DENIED","message":"fixture-only"}}`),
		[]byte(`{"error":{"status":"INVALID_ARGUMENT","message":"fixture-only"}}`),
		[]byte(`{"error":{"status":"unknown-status","message":"fixture-only"}}`),
	} {
		f.Add(raw)
	}
	f.Fuzz(func(t *testing.T, raw []byte) {
		if len(raw) > 4096 {
			return
		}
		status, reason := parseGeminiLiveError(raw)
		switch status {
		case "UNKNOWN", "CANCELLED", "INVALID_ARGUMENT", "DEADLINE_EXCEEDED", "NOT_FOUND", "ALREADY_EXISTS", "PERMISSION_DENIED", "RESOURCE_EXHAUSTED", "FAILED_PRECONDITION", "ABORTED", "OUT_OF_RANGE", "UNIMPLEMENTED", "INTERNAL", "UNAVAILABLE", "DATA_LOSS", "UNAUTHENTICATED":
		default:
			t.Fatal("arbitrary provider status returned")
		}
		switch reason {
		case "malformed response", "provider rejected credentials or request", "provider rejected request", "provider quota or rate limit", "provider returned error":
		default:
			t.Fatal("arbitrary provider message returned")
		}
	})
}
