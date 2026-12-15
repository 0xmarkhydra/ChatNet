package main

import (
	"net/http/httptest"
	"strings"
	"testing"
)

func TestInterpretationEventsTwoDirections(t *testing.T) {
	raw := []byte(`{"serverContent":{"inputTranscription":{"text":"Xin chào","languageCode":"vi"},"outputTranscription":{"text":"Hello","languageCode":"en","finished":true}}}`)
	forward := interpretationEvents(raw, "vi", "en")
	if len(forward) != 2 || forward[0].Type != "original" || forward[1].Type != "translated" || forward[1].Target != "en" || !forward[1].Finished {
		t.Fatalf("unexpected forward: %+v", forward)
	}
	if reverse := interpretationEvents(raw, "en", "vi"); len(reverse) != 0 {
		t.Fatalf("incorrect reverse: %+v", reverse)
	}
	raw = []byte(`{"serverContent":{"inputTranscription":{"text":"Good morning","languageCode":"en-US"},"outputTranscription":{"text":"Chào buổi sáng","languageCode":"vi"}}}`)
	reverse := interpretationEvents(raw, "en", "vi")
	if len(reverse) != 2 || reverse[1].Target != "vi" {
		t.Fatalf("unexpected reverse: %+v", reverse)
	}
}

func TestInterpretationIgnoresUnlabeledOriginalAndWrongTarget(t *testing.T) {
	raw := []byte(`{"serverContent":{"inputTranscription":{"text":"Unknown"},"outputTranscription":{"text":"Wrong","languageCode":"ja"}}}`)
	if events := interpretationEvents(raw, "en", "vi"); len(events) != 0 {
		t.Fatalf("unexpected events: %+v", events)
	}
}

func TestInterpretationTicketRequiresAuthentication(t *testing.T) {
	r := httptest.NewRequest("POST", "/api/calls/interpretation/session", nil)
	w := httptest.NewRecorder()
	(&server{}).createInterpretationSession(w, r)
	if w.Code != 401 {
		t.Fatalf("status=%d", w.Code)
	}
}

func TestInterpretationDisablesTargetEcho(t *testing.T) {
	setup := interpretationSetup("vi")["setup"].(map[string]any)
	config := setup["generationConfig"].(map[string]any)["translationConfig"].(map[string]any)
	if config["targetLanguageCode"] != "vi" || config["echoTargetLanguage"] != false {
		t.Fatalf("bad config: %+v", config)
	}
}

func TestInterpretationAllowedOrigins(t *testing.T) {
	t.Setenv("CHATNET_WEB_URL", "https://chat.codelocal.cloud")
	for _, tc := range []struct {
		name    string
		origins []string
		allowed bool
	}{
		{"native", nil, true},
		{"web", []string{"https://chat.codelocal.cloud"}, true},
		{"flutter railway", []string{"https://chatnet-flutter-web-production.up.railway.app"}, true},
		{"desktop", []string{"app://soco"}, true},
		{"local", []string{"http://127.0.0.1:5173"}, true},
		{"unknown railway app", []string{"https://unrelated-production.up.railway.app"}, false},
		{"lookalike", []string{"https://chatnet-flutter-web-production.up.railway.app.example.com"}, false},
		{"insecure railway", []string{"http://chatnet-flutter-web-production.up.railway.app"}, false},
		{"null origin", []string{"null"}, false},
		{"empty origin", []string{""}, false},
		{"multiple origins", []string{"https://chatnet-flutter-web-production.up.railway.app", "https://example.com"}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			r := httptest.NewRequest("GET", "/api/calls/interpretation/stream", nil)
			for _, origin := range tc.origins {
				r.Header.Add("Origin", origin)
			}
			if got := interpretationAllowedOrigin(r); got != tc.allowed {
				t.Fatalf("allowed=%v, want %v", got, tc.allowed)
			}
		})
	}
}

func TestInterpretationAudioEvents(t *testing.T) {
	raw := []byte(`{"serverContent":{"outputTranscription":{"languageCode":"vi"},"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"AQI="}},{"inlineData":{"mimeType":"audio/pcm;rate=16000","data":"AQI="}},{"inlineData":{"mimeType":"audio/pcm","data":"AQ=="}},{"inlineData":{"mimeType":"audio/pcm","data":"!!!"}}]}}}`)
	got := interpretationAudioEvents(raw, "en", "vi")
	if len(got) != 1 || got[0]["data"] != "AQI=" || got[0]["source"] != "en" || got[0]["target"] != "vi" {
		t.Fatalf("unexpected audio events: %+v", got)
	}
	if got := interpretationAudioEvents(raw, "vi", "en"); len(got) != 0 {
		t.Fatalf("wrong direction: %+v", got)
	}
	if got := interpretationEvents(raw, "en", "vi"); len(got) != 0 {
		t.Fatalf("legacy text events changed: %+v", got)
	}
}

// interpretationLanguageMatchesLegacy is the pre-refactor matcher for parity.
func interpretationLanguageMatchesLegacy(code, expected string) bool {
	if code == "" {
		return false
	}
	a, b := interpretationLanguage(code), interpretationLanguage(expected)
	if a != "" && a == b {
		return true
	}
	// Providers may emit regional tags for a base language. Do not conflate
	// separately selected Chinese scripts or Portuguese variants.
	return !strings.Contains(expected, "-") && strings.EqualFold(strings.Split(code, "-")[0], expected)
}

func TestInterpretationLanguageMatchParity(t *testing.T) {
	values := []string{
		"", "en", "EN", " en ", "en-us", "EN-US", "en-us-extra", "en-", "-en", "en--us",
		"vi", "vi-vn", "fil", "tl", "no", "nb", "zh", "zh-hans", "zh-hant",
		"pt", "pt-br", "pt-pt", "und", "unrecognized-tag",
	}
	for _, code := range values {
		for _, expected := range values {
			want := interpretationLanguageMatchesLegacy(code, expected)
			if got := interpretationLanguageMatches(code, expected); got != want {
				t.Fatalf("match(%q, %q) = %t; legacy %t", code, expected, got, want)
			}
		}
	}
}

func BenchmarkInterpretationLanguageMatch(b *testing.B) {
	for _, tc := range []struct{ name, code, expected string }{
		{"knownAlias", "tl", "fil"},
		{"lowercaseRegionalFallback", "en-us", "en"},
		{"multipleSubtags", "en-us-extra", "en"},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				if !interpretationLanguageMatches(tc.code, tc.expected) {
					b.Fatal("fixture should match")
				}
			}
		})
	}
}
