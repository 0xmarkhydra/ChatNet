package main

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"math"
	"testing"
)

func TestSpeakerCalibrationRemapsProviderLabelsAndUnknown(t *testing.T) {
	words := []timedSpeakerWord{
		{speakerWord: speakerWord{Text: "sample", Speaker: "spk_2"}, start: .1, end: .3},
		{speakerWord: speakerWord{Text: "self", Speaker: "spk_2"}, start: .4, end: .8},
		{speakerWord: speakerWord{Text: "sample", Speaker: "spk_1"}, start: 2.1, end: 2.3},
		{speakerWord: speakerWord{Text: "other", Speaker: "spk_1"}, start: 2.4, end: 2.8},
		{speakerWord: speakerWord{Text: "Xin", Speaker: "spk_2"}, start: 4.1, end: 4.3},
		{speakerWord: speakerWord{Text: "chào", Speaker: "spk_2"}, start: 4.4, end: 4.6},
		{speakerWord: speakerWord{Text: "Hello", Speaker: "spk_1"}, start: 5, end: 5.3},
		{speakerWord: speakerWord{Text: "Unknown", Speaker: "spk_3"}, start: 6, end: 6.4},
		{speakerWord: speakerWord{Text: "unlabeled"}, start: 6.5, end: 6.9},
	}
	ticket := interpretationTicket{Source: "en", Target: "vi", SpeakerAware: true}
	events, ok := calibratedUtterances(words, 1.5, 2, 3.5, 4, ticket)
	if !ok || len(events) != 3 || events[0].Speaker != "self" || events[0].Text != "Xin chào" || events[0].Source != "vi" || events[0].Target != "en" || events[1].Speaker != "other" || events[1].Target != "vi" || events[2].Speaker != "unknown" {
		t.Fatalf("unexpected events: %+v, %v", events, ok)
	}
	// The model may renumber labels on every request.
	for i := range words {
		switch words[i].Speaker {
		case "spk_1":
			words[i].Speaker = "x"
		case "spk_2":
			words[i].Speaker = "y"
		}
	}
	again, ok := calibratedUtterances(words, 1.5, 2, 3.5, 4, ticket)
	if !ok || again[0] != events[0] || again[1] != events[1] {
		t.Fatalf("provider labels changed attribution: %+v", again)
	}
	// If the same label appears in both reference clips, refuse to assign either person.
	words[2].Speaker = "y"
	words[3].Speaker = "y"
	unknown, ok := calibratedUtterances(words, 1.5, 2, 3.5, 4, ticket)
	if ok || len(unknown) != 1 || unknown[0].Speaker != "unknown" {
		t.Fatalf("ambiguous calibration: %+v", unknown)
	}
}

func TestSpeakerWordAnnotationsRejectInvalidOffsetsAndSort(t *testing.T) {
	raw := []byte(`{"status":"completed","steps":[{"type":"model_output","content":[{"type":"text","annotations":[{"type":"word_info","text":"world","speaker":"spk_1","start_offset":"1.000s","end_offset":"1.400s"},{"type":"word_info","text":"hello","speaker":"spk_1","start_offset":"0.100s","end_offset":"0.400s"},{"type":"word_info","text":"invalid","start_offset":"NaNs","end_offset":"2s"},{"type":"word_info","text":"outside","start_offset":"8s","end_offset":"9s"}]}]}]}`)
	words, err := speakerWords(raw, 2)
	if err != nil || len(words) != 2 || words[0].Text != "hello" || words[1].Text != "world" {
		t.Fatalf("words=%+v err=%v", words, err)
	}
	if _, err = speakerWords([]byte(`{"status":"failed"}`), 2); err == nil {
		t.Fatal("accepted incomplete response")
	}
}

func TestSpeakerWordJoiningAcrossLanguages(t *testing.T) {
	for _, tc := range []struct {
		name  string
		words []string
		want  string
	}{
		{"vietnamese", []string{"  Xin", "chào", "bạn", "!"}, "Xin chào bạn!"},
		{"english_explicit_space", []string{"Good", " morning", ",", "friend", "."}, "Good morning, friend."},
		{"simplified_chinese_contiguous_words", []string{"你", "好", "世界", "！"}, "你好世界！"},
		{"traditional_chinese", []string{"臺", "灣", "！"}, "臺灣！"},
		{"japanese_han_kana", []string{"旅", "行", "です", "。"}, "旅行です。"},
		{"japanese_katakana", []string{"ホテル", "へ", "。"}, "ホテルへ。"},
		{"korean", []string{"안녕하세요", "친구", "!"}, "안녕하세요 친구!"},
		{"mixed_numbers", []string{"Tour", "2025", ":", "東京", "。"}, "Tour 2025: 東京。"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var got string
			for _, word := range tc.words {
				got = appendSpeakerWord(got, word)
			}
			if got != tc.want {
				t.Fatalf("joined words = %q, want %q", got, tc.want)
			}
		})
	}
}

func TestSpeakerWordAnnotationCountBoundaries(t *testing.T) {
	for _, n := range []int{2000, 2001} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			annotations := make([]speakerWord, n)
			for i := range annotations {
				annotations[i] = speakerWord{Type: "word_info", Text: fmt.Sprintf("word-%04d", i), Speaker: "fixture", Start: "0.1s", End: "0.2s"}
			}
			raw, err := json.Marshal(map[string]any{"status": "completed", "steps": []any{map[string]any{"content": []any{map[string]any{"annotations": annotations}}}}})
			if err != nil {
				t.Fatal(err)
			}
			got, err := speakerWords(raw, 2)
			if n > 2000 {
				if err == nil || got != nil {
					t.Fatal("oversized transcript returned partial results")
				}
				return
			}
			if err != nil || len(got) != n {
				t.Fatalf("transcript count %d, error %v", len(got), err)
			}
			for i, word := range got {
				if word.speakerWord != annotations[i] || word.start != .1 || word.end != .2 {
					t.Fatalf("word %d not preserved in stable timestamp order", i)
				}
			}
		})
	}
}

func TestSpeakerVADSilenceAndBoundedTurns(t *testing.T) {
	quiet := make([]byte, 3200)
	voice := make([]byte, 3200)
	for i := 0; i < len(voice)/2; i++ {
		binary.LittleEndian.PutUint16(voice[i*2:], uint16(int16(math.Sin(float64(i)*.2)*8000)))
	}
	gate := speakerVAD{}
	for i := 0; i < 80; i++ {
		if gate.push(quiet, false) != nil {
			t.Fatal("silence emitted")
		}
	}
	if len(gate.pre) > speakerPCMSecond/5 {
		t.Fatal("unbounded pre-roll")
	}
	for i := 0; i < 8; i++ {
		if gate.push(voice, false) != nil {
			t.Fatal("speech ended before silence")
		}
	}
	var utterance []byte
	for i := 0; i < 5; i++ {
		if got := gate.push(quiet, false); got != nil {
			utterance = got
		}
	}
	if len(utterance) == 0 || len(utterance) > speakerMaxTurn+len(voice) {
		t.Fatalf("invalid utterance length %d", len(utterance))
	}
	wav := speakerWAV(utterance)
	if string(wav[:4]) != "RIFF" || binary.LittleEndian.Uint32(wav[24:]) != 16000 || int(binary.LittleEndian.Uint32(wav[40:])) != len(utterance) {
		t.Fatal("invalid PCM WAV")
	}
	gate = speakerVAD{}
	for i := 0; i < 5; i++ {
		gate.push(voice, true)
	}
	for i := 0; i < 5; i++ {
		if gate.push(quiet, true) != nil {
			t.Fatal("short calibration accepted")
		}
	}
}

func TestSpeakerLanguageCatalog(t *testing.T) {
	for _, code := range []string{"vi", "en", "ja", "zh-Hans", "pt-BR", "fil"} {
		if !speakerAwareLanguage(code) {
			t.Fatalf("missing %s", code)
		}
	}
	for _, code := range []string{"zh-Hant", "pt-PT", "eo", "zu", "unknown"} {
		if speakerAwareLanguage(code) {
			t.Fatalf("accepted %s", code)
		}
	}
	_, err := json.Marshal(interpretationTicket{Source: "en", Target: "vi", SpeakerAware: true})
	if err != nil {
		t.Fatal(err)
	}
}

func TestSpeakerPlainTextWithoutAnnotations(t *testing.T) {
	raw := []byte(`{"status":"completed","steps":[{"type":"user_input","content":[{"type":"text","text":"reference"}]},{"type":"model_output","content":[{"type":"text","text":"Hello there."}]}]}`)
	got, err := speakerPlainText(raw)
	if err != nil || got != "Hello there." {
		t.Fatalf("text=%q err=%v", got, err)
	}
	if _, err = speakerPlainText([]byte(`{"status":"failed"}`)); err == nil {
		t.Fatal("incomplete response accepted")
	}
}
func TestSpeakerCalibrationAllowsLongerSample(t *testing.T) {
	quiet := make([]byte, 3200)
	voice := make([]byte, 3200)
	for i := 0; i < len(voice)/2; i++ {
		binary.LittleEndian.PutUint16(voice[2*i:], uint16(int16(math.Sin(float64(i)*.2)*8000)))
	}
	gate := speakerVAD{}
	for i := 0; i < 60; i++ {
		if got := gate.push(voice, true); got != nil {
			t.Fatal("sample cut at old five second limit")
		}
	}
	for i := 0; i < 7; i++ {
		if got := gate.push(quiet, true); got != nil {
			t.Fatal("premature sample completion")
		}
	}
	if got := gate.push(quiet, true); len(got) == 0 {
		t.Fatal("sample not completed")
	}
}
