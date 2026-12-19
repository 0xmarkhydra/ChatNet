package main

import (
	"context"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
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

func TestInterpretationPreservesSpeakerVoices(t *testing.T) {
	t.Setenv("GEMINI_INTERPRETATION_MODEL", "")
	for _, target := range []string{"vi", "zh"} {
		setup := interpretationSetup(target)["setup"].(map[string]any)
		generation := setup["generationConfig"].(map[string]any)
		if setup["model"] != "models/gemini-4-live-translate" || generation["speechConfig"] != nil {
			t.Fatal("a fixed voice would replace every participant's voice")
		}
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

func TestInterpretationLanguageDecision(t *testing.T) {
	for _, pair := range [][2]string{{"ja", "ko"}, {"de", "fr"}, {"vi", "zh-Hans"}, {"zh-Hant", "en"}} {
		ticket := interpretationTicket{Source: pair[0], Target: pair[1]}
		for label, want := range map[string]string{"A": pair[0], "B": pair[1], pair[0]: pair[0], pair[1]: pair[1], "X": "", "other": ""} {
			got, err := detectedLanguage(strings.NewReader(`{"candidates":[{"content":{"parts":[{"text":"[\"`+label+`\",\"hello\",\"bonjour\"]"}]}}]}`), ticket)
			if got.source != want || (err != nil) != (label == "other") {
				t.Fatalf("%v %s: %q %v", pair, label, got, err)
			}
		}
	}
}

func TestInterpretationShortReplies(t *testing.T) {
	vad := speakerVAD{shortReplies: true}
	voice := make([]byte, 1280)
	for i := 1; i < len(voice); i += 4 {
		voice[i] = 32
	}
	quiet := make([]byte, len(voice))
	for _, frames := range []int{1, 6} {
		for i := 0; i < frames; i++ {
			vad.push(voice, false)
		}
		var got []byte
		for i := 0; i < 12; i++ {
			if chunk := vad.push(quiet, false); chunk != nil {
				got = chunk
			}
		}
		if (len(got) > 0) != (frames == 6) {
			t.Fatalf("%d voice frames: got %d bytes", frames, len(got))
		}
	}
}

func TestInterpretationRouteReplies(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	turns := make(chan []byte, 4)
	for _, i := range []byte{1, 0, 2, 3} {
		turns <- []byte{i}
	}
	close(turns)
	replies := routeReplies(ctx, interpretationTicket{Source: "ja", Target: "de"}, turns, func(_ context.Context, ticket interpretationTicket, pcm []byte) (interpretedTurn, error) {
		if pcm[0] == 0 {
			return interpretedTurn{}, nil
		}
		a, b := ticket.Source, ticket.Target
		if pcm[0] == 2 {
			a, b = b, a
		}
		return interpretedTurn{source: a, target: b}, nil
	})
	for i, source := range []string{"ja", "de", "ja"} {
		select {
		case r := <-replies:
			if r.source != source || len(r.pcm) != 1 || r.pcm[0] != byte(i+1) {
				t.Fatalf("wrong voice or direction at turn %d", i+1)
			}
		case <-ctx.Done():
			t.Fatal("lost queued turn")
		}
	}
}

func TestInterpretationMeetingBackground(t *testing.T) {
	vad := speakerVAD{shortReplies: true}
	frame := make([]byte, 1280)
	for i := 0; i < 27; i++ {
		// 600 ms of speech followed by 480 ms of quieter room noise.
		for j := 1; j < len(frame); j += 4 {
			if i < 15 {
				frame[j] = 32
			} else {
				frame[j] = 4
			}
		}
		if got := vad.push(frame, false); got != nil {
			if i < 26 {
				t.Fatal("speech cut too early")
			}
			return
		}
	}
	t.Fatal("background noise kept the turn open")
}

func TestInterpretationTextDoesNotWaitForAudio(t *testing.T) {
	for _, device := range []bool{false, true} {
		ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		replies := make(chan routedReply, 2)
		for _, text := range []string{"one", "two"} {
			replies <- routedReply{interpretedTurn: interpretedTurn{source: "de", target: "en", translation: text}}
		}
		events := make(chan any, 8)
		blocked := make(chan struct{}, 2)
		go deliverReplies(ctx, replies, func(event any) error { events <- event; return nil }, device, func(ctx context.Context, _ interpretedTurn, _ string) ([]byte, error) {
			blocked <- struct{}{}
			<-ctx.Done()
			return nil, ctx.Err()
		})
		texts, reads := 0, 0
		for texts < 2 || device && reads < 2 {
			select {
			case e := <-events:
				switch msg := e.(type) {
				case interpretationEvent:
					if msg.Type == "translated" {
						texts++
					}
				case map[string]string:
					if msg["type"] == "read" {
						reads++
					}
				}
			case <-ctx.Done():
				t.Fatalf("device=%v: text stalled behind speech", device)
			}
		}
		if device {
			select {
			case <-blocked:
				t.Fatal("device mode called remote speech")
			default:
			}
		} else {
			select {
			case <-blocked:
			case <-ctx.Done():
				t.Fatal("missing speech request")
			}
		}
		cancel()
	}
}

func TestInterpretationQuotaFallsBackOnce(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	replies := make(chan routedReply, 2)
	reads := make(chan string, 2)
	for _, text := range []string{"one", "two"} {
		replies <- routedReply{interpretedTurn: interpretedTurn{source: "de", target: "en", translation: text}}
	}
	calls := 0
	go deliverReplies(ctx, replies, func(event any) error {
		if msg, ok := event.(map[string]string); ok && msg["type"] == "read" {
			reads <- msg["text"]
		}
		return nil
	}, false, func(context.Context, interpretedTurn, string) ([]byte, error) { calls++; return nil, errGeminiQuota })
	for _, want := range []string{"one", "two"} {
		select {
		case got := <-reads:
			if got != want {
				t.Fatalf("got %s want %s", got, want)
			}
		case <-ctx.Done():
			t.Fatal("device speech missing")
		}
	}
	if calls != 1 {
		t.Fatalf("repeated requests after quota: %d", calls)
	}
}

func TestInterpretationKeepsMidSentencePause(t *testing.T) {
	vad := speakerVAD{shortReplies: true}
	frame := make([]byte, 1280)
	for i := 0; i < 52; i++ {
		clear(frame)
		if i < 15 || i >= 25 && i < 40 {
			for j := 1; j < len(frame); j += 4 {
				frame[j] = 32
			}
		}
		got := vad.push(frame, false)
		if got != nil && i < 40 {
			t.Fatal("400ms pause split a sentence")
		}
		if i == 51 && len(got) != 52*len(frame) {
			t.Fatal("lost start or end of utterance")
		}
	}
}

func TestInterpretationSteadyBackground(t *testing.T) {
	pcm := make([]byte, speakerPCMSecond)
	for i := 1; i < len(pcm); i += 4 {
		pcm[i] = 8
	}
	if !steadyBackground(pcm) || steadyBackground(pcm[:speakerPCMSecond/4]) {
		t.Fatal("only sustained steady noise should be rejected")
	}
	for i := 1; i < len(pcm)/2; i += 4 {
		pcm[i] = 32
	}
	if steadyBackground(pcm) {
		t.Fatal("variable speech energy rejected")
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
