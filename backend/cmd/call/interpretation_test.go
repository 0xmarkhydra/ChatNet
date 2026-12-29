package main

import (
	"bytes"
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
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

func TestInterpretationVoiceRegistersOffline(t *testing.T) {
	for _, tc := range []struct {
		name          string
		hz, amplitude float64
		samples       int
		want          string
	}{
		{"low", 100, 3500, 3200, "Charon"},
		{"lower_mid", 140, 3500, 3200, "Puck"},
		{"upper_mid", 195, 3500, 3200, "Kore"},
		{"high", 250, 3500, 3200, "Aoede"},
		{"low_louder", 100, 12000, 3200, "Charon"},
		{"silence", 100, 0, 3200, "Kore"},
		{"short", 140, 3500, 640, "Kore"},
		{"empty", 100, 3500, 0, "Kore"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			// Synthetic periodic PCM, not a voice recording or identity.
			pcm := make([]byte, tc.samples*2)
			for i := 0; i < tc.samples; i++ {
				sample := int16(tc.amplitude * math.Sin(2*math.Pi*tc.hz*float64(i)/16000))
				binary.LittleEndian.PutUint16(pcm[2*i:], uint16(sample))
			}
			before := bytes.Clone(pcm)
			if got := interpretationVoice(pcm); got != tc.want || !bytes.Equal(pcm, before) {
				t.Fatalf("register=%s, want %s; PCM changed=%t", got, tc.want, !bytes.Equal(pcm, before))
			}
		})
	}
}

func TestInterpretationSpeechPCMOffline(t *testing.T) {
	makeWAV := func(samples ...int16) []byte {
		b := make([]byte, 44+2*len(samples))
		copy(b, "RIFF")
		copy(b[8:], "WAVEfmt ")
		copy(b[36:], "data")
		le := binary.LittleEndian
		le.PutUint32(b[4:], uint32(len(b)-8))
		le.PutUint32(b[16:], 16)
		le.PutUint16(b[20:], 1)
		le.PutUint16(b[22:], 1)
		le.PutUint32(b[24:], 24000)
		le.PutUint32(b[28:], 48000)
		le.PutUint16(b[32:], 2)
		le.PutUint16(b[34:], 16)
		le.PutUint32(b[40:], uint32(2*len(samples)))
		for i, sample := range samples {
			le.PutUint16(b[44+2*i:], uint16(sample))
		}
		return b
	}
	for _, tc := range []struct {
		name     string
		samples  []int16
		trailing bool
		want     bool
	}{
		{"positive_boundary", []int16{0, 257, 0}, false, true},
		{"negative_boundary", []int16{0, -257, 0}, false, true},
		{"quiet_boundary", []int16{-256, 256, 0}, false, false},
		{"zero", []int16{0, 0, 0}, false, false},
		{"metadata_not_audio", []int16{-1000, 1000}, true, true},
		{"quiet_with_metadata", []int16{0, 0}, true, false},
		{"signed_limits", []int16{-32768, 32767}, false, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			wav := makeWAV(tc.samples...)
			want := bytes.Clone(wav[44:])
			if tc.trailing {
				wav = append(wav, []byte("LIST\x04\x00\x00\x00INFO")...)
				binary.LittleEndian.PutUint32(wav[4:], uint32(len(wav)-8))
			}
			got, err := speechPCM(wav)
			if tc.want {
				if err != nil || !bytes.Equal(got, want) {
					t.Fatalf("PCM mismatch: %v", err)
				}
			} else if err == nil || len(got) != 0 {
				t.Fatal("quiet samples must not be playable")
			}
		})
	}
	for _, tc := range []struct {
		name   string
		update func([]byte) []byte
	}{
		{"stereo", func(b []byte) []byte { binary.LittleEndian.PutUint16(b[22:], 2); return b }},
		{"wrong_rate", func(b []byte) []byte { binary.LittleEndian.PutUint32(b[24:], 16000); return b }},
		{"wrong_bits", func(b []byte) []byte { binary.LittleEndian.PutUint16(b[34:], 8); return b }},
		{"truncated", func(b []byte) []byte { return b[:len(b)-1] }},
		{"no_data", func(b []byte) []byte { binary.LittleEndian.PutUint32(b[40:], 0); return b }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := speechPCM(tc.update(makeWAV(1000, -1000)))
			if err == nil || len(got) != 0 {
				t.Fatal("noncanonical PCM must not be playable")
			}
		})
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

func TestInterpretationDecisionBoundariesOffline(t *testing.T) {
	ticket := interpretationTicket{Source: "vi", Target: "zh-Hant"}
	response := func(text string) []byte {
		b, err := json.Marshal(map[string]any{"candidates": []any{
			map[string]any{"content": map[string]any{"parts": []any{map[string]string{"text": text}}}},
		}})
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	decision := func(label, original, translation string) []byte {
		b, err := json.Marshal([]string{label, original, translation})
		if err != nil {
			t.Fatal(err)
		}
		return response(string(b))
	}
	long := strings.Repeat("旅", 1333) + "x" // Exactly 4000 UTF-8 bytes.
	for _, tc := range []struct {
		name      string
		raw       []byte
		want      interpretedTurn
		wantError bool
	}{
		{"forward_trim", decision(" A ", "  Đừng thêm đường!  ", " 不要加糖！ "), interpretedTurn{"vi", "zh-Hant", "Đừng thêm đường!", "不要加糖！"}, false},
		{"reverse_exact", decision("zh-Hant", "兩張票 120 元", "Hai vé 120 tệ"), interpretedTurn{"zh-Hant", "vi", "兩張票 120 元", "Hai vé 120 tệ"}, false},
		{"unicode_limit_source", decision("A", long, "Đã dịch"), interpretedTurn{"vi", "zh-Hant", long, "Đã dịch"}, false},
		{"unicode_limit_target", decision("B", "明天", long), interpretedTurn{"zh-Hant", "vi", "明天", long}, false},
		{"source_over_limit", decision("A", long+"x", "明天"), interpretedTurn{}, true},
		{"target_over_limit", decision("B", "明天", long+"x"), interpretedTurn{}, true},
		{"blank_source", decision("A", " \t\n ", "明天"), interpretedTurn{}, true},
		{"blank_target", decision("B", "明天", " \t "), interpretedTurn{}, true},
		{"no_speech", decision("X", "", ""), interpretedTurn{}, false},
		{"no_candidates", []byte(`{"candidates":[]}`), interpretedTurn{}, true},
		{"multiple_candidates", []byte(`{"candidates":[{},{}]}`), interpretedTurn{}, true},
		{"missing_parts", []byte(`{"candidates":[{"content":{"parts":[]}}]}`), interpretedTurn{}, true},
		{"not_a_decision", response("ordinary transcript"), interpretedTurn{}, true},
		{"incomplete_decision", response(`["A","Xin chào"]`), interpretedTurn{}, true},
		{"extra_decision_field", response(`["A","Xin chào","你好","extra"]`), interpretedTurn{}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := detectedLanguage(bytes.NewReader(tc.raw), ticket)
			if (err != nil) != tc.wantError || got != tc.want {
				t.Fatalf("decision mismatch: direction=%s/%s, lengths=%d/%d, error=%v", got.source, got.target, len(got.original), len(got.translation), err)
			}
		})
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

func TestInterpretationAudioChunkBoundariesOffline(t *testing.T) {
	for _, size := range []int{2, 47998, 48000, 48002, 96002} {
		t.Run(fmt.Sprint(size), func(t *testing.T) {
			ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
			defer cancel()
			turn := interpretedTurn{source: "vi", target: "ja", original: "Đã đến ga", translation: "駅に着きました"}
			replies := make(chan routedReply, 1)
			replies <- routedReply{interpretedTurn: turn}
			events := make(chan any, 8)
			synthesis := make(chan interpretedTurn, 2)
			done := make(chan struct{})
			pcm := make([]byte, size)
			for i := range pcm {
				pcm[i] = byte(i % 251)
			}
			before := bytes.Clone(pcm)
			go func() {
				defer close(done)
				deliverReplies(ctx, replies, func(event any) error {
					select {
					case events <- event:
						return nil
					case <-ctx.Done():
						return ctx.Err()
					}
				}, false, func(_ context.Context, got interpretedTurn, _ string) ([]byte, error) {
					synthesis <- got
					return pcm, nil
				})
			}()
			next := func() any {
				t.Helper()
				select {
				case e := <-events:
					return e
				case <-ctx.Done():
					t.Fatal("missing interpretation event")
					return nil
				}
			}
			for _, want := range []interpretationEvent{
				{"original", turn.source, turn.target, turn.original, true},
				{"translated", turn.source, turn.target, turn.translation, true},
			} {
				if got, ok := next().(interpretationEvent); !ok || got != want {
					t.Fatal("text or direction mismatch")
				}
			}
			offset := 0
			for offset < size {
				n := min(48000, size-offset)
				got, ok := next().(map[string]any)
				if !ok || got["type"] != "audio" || got["source"] != turn.source || got["target"] != turn.target {
					t.Fatal("audio direction mismatch")
				}
				data, ok := got["data"].([]byte)
				if !ok || !bytes.Equal(data, before[offset:offset+n]) {
					t.Fatalf("audio chunk mismatch at %d", offset)
				}
				offset += n
			}
			if boundary, ok := next().(interpretationEvent); !ok || boundary != (interpretationEvent{Type: "boundary", Source: turn.source, Target: turn.target}) {
				t.Fatal("missing or incorrect boundary")
			}
			cancel()
			select {
			case <-done:
			case <-time.After(time.Second):
				t.Fatal("delivery did not stop")
			}
			if len(synthesis) != 1 || <-synthesis != turn || len(events) != 0 || !bytes.Equal(pcm, before) {
				t.Fatal("duplicate synthesis, extra event or modified PCM")
			}
		})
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

// This transport cannot reach a provider, even if the noise gate regresses.
type offlineNoiseTransport func(*http.Request) (*http.Response, error)

func (f offlineNoiseTransport) RoundTrip(r *http.Request) (*http.Response, error) {
	return f(r)
}

func TestInterpretationSustainedNoiseSkipsProvider(t *testing.T) {
	original := http.DefaultTransport
	calls := 0
	http.DefaultTransport = offlineNoiseTransport(func(*http.Request) (*http.Response, error) {
		calls++
		return nil, fmt.Errorf("provider request is not permitted in this test")
	})
	defer func() { http.DefaultTransport = original }()
	// Use synthetic PCM only. At 15 complete frames the steady-background
	// gate should reject sustained energy for each language direction.
	const frame = speakerPCMSecond / 25
	for _, frames := range []int{15, 25, 125} {
		for _, amplitude := range []int16{512, 2048, 32767} {
			pcm := make([]byte, frame*frames)
			for i := 0; i < len(pcm); i += 2 {
				binary.LittleEndian.PutUint16(pcm[i:], uint16(amplitude))
			}
			for _, ticket := range []interpretationTicket{{Source: "vi", Target: "en"}, {Source: "en", Target: "vi"}, {Source: "ja", Target: "ko"}} {
				ctx, stop := context.WithCancel(context.Background())
				stop()
				turn, err := spokenLanguage(ctx, ticket, pcm)
				if err != nil || turn != (interpretedTurn{}) || calls != 0 {
					t.Fatalf("%d frames amplitude %d: expected no interpretation or provider call, got %v", frames, amplitude, err)
				}
			}
		}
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
