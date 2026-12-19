package main

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"
)

// Opt-in only. Four synthetic 16 kHz mono PCM clips: Mandarin, Vietnamese,
// Mandarin, Mandarin. No recording, credentials or transcripts in test logs.
func TestInterpretationLiveSamples(t *testing.T) {
	dir := os.Getenv("CHATNET_INTERPRETATION_SAMPLES")
	if dir == "" {
		t.Skip("no synthetic samples")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	ticket := interpretationTicket{Source: "zh-Hans", Target: "vi"}
	var voices []string
	for i, source := range []string{"zh-Hans", "vi", "zh-Hans", "zh-Hans"} {
		pcm, err := os.ReadFile(dir + "/" + string(rune('0'+i)) + ".pcm")
		if err != nil || len(pcm) == 0 || len(pcm) > speakerMaxTurn || len(pcm)%2 != 0 {
			t.Fatal("invalid sample", i)
		}
		start := time.Now()
		turn, err := spokenLanguage(ctx, ticket, pcm)
		if err != nil || turn.source != source || turn.translation == "" {
			t.Errorf("sample %d: wrong direction or no text: %v", i, err)
			continue
		}
		t.Logf("sample %d: %s to %s, text ready for device speech after %v", i, turn.source, turn.target, time.Since(start).Round(time.Millisecond))
		voice := interpretationVoice(pcm)
		voices = append(voices, voice)
		audio, err := translatedSpeech(ctx, turn, voice)
		if err != nil {
			t.Errorf("sample %d: no synthesized audio: %v", i, err)
			continue
		}
		t.Logf("sample %d: %s, %.1fs audio, remote ready after %v", i, voice, float64(len(audio))/48000, time.Since(start).Round(time.Millisecond))
	}
	if len(voices) != 4 || voices[0] != voices[3] || voices[0] == voices[1] || voices[0] == voices[2] || voices[1] == voices[2] {
		t.Errorf("expected three presets in A-B-C-A order, got %v", voices)
	}
}

func TestInterpretationLiveAccuracy(t *testing.T) {
	dir := os.Getenv("CHATNET_INTERPRETATION_SAMPLES")
	if dir == "" {
		t.Skip("no synthetic samples")
	}
	ticket := interpretationTicket{Source: "zh-Hans", Target: "vi"}
	for _, tc := range []struct{ file, source, original, translation string }{
		{"0", "zh-Hans", "热茶", "trà nóng"},
		{"1", "vi", "cơm chiên", "炒饭"},
		{"2", "zh-Hans", "黑咖啡", "cà phê đen"},
		{"3", "zh-Hans", "不要加糖", "đường"},
		{"pink", "", "", ""},
		{"tone", "", "", ""},
	} {
		pcm, err := os.ReadFile(dir + "/" + tc.file + ".pcm")
		if err != nil || len(pcm) == 0 || len(pcm) > speakerMaxTurn || len(pcm)%2 != 0 {
			t.Fatal("invalid fixture", tc.file)
		}
		vad := speakerVAD{shortReplies: true}
		var segments [][]byte
		stream := append(pcm, make([]byte, speakerPCMSecond)...)
		for len(stream) >= 1280 {
			if segment := vad.push(stream[:1280], false); segment != nil {
				segments = append(segments, segment)
			}
			stream = stream[1280:]
		}
		if len(segments) != 1 {
			t.Errorf("%s: expected one segment, got %d", tc.file, len(segments))
			continue
		}
		start := time.Now()
		turn, err := spokenLanguage(context.Background(), ticket, segments[0])
		if err != nil || turn.source != tc.source || !strings.Contains(strings.ToLower(turn.original), tc.original) || !strings.Contains(strings.ToLower(turn.translation), tc.translation) {
			t.Errorf("%s: unexpected transcript, translation or direction: %v", tc.file, err)
			continue
		}
		t.Logf("%s: passed in %v", tc.file, time.Since(start).Round(time.Millisecond))
	}
}
