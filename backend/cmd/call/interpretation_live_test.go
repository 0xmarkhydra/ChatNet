package main

import (
	"context"
	"encoding/base64"
	"os"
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
	for i, source := range []string{"zh-Hans", "vi", "zh-Hans", "zh-Hans"} {
		pcm, err := os.ReadFile(dir + "/" + string(rune('0'+i)) + ".pcm")
		if err != nil || len(pcm) == 0 || len(pcm) > speakerMaxTurn || len(pcm)%2 != 0 {
			t.Fatal("invalid sample", i)
		}
		turn, err := spokenLanguage(ctx, ticket, pcm)
		if err != nil || turn.source != source || turn.translation == "" {
			t.Errorf("sample %d: wrong direction or no text: %v", i, err)
			continue
		}
		t.Logf("sample %d: %s to %s, text received", i, turn.source, turn.target)
		conn, err := connectGeminiLiveWithSetup(ctx, interpretationSetup(turn.target))
		if err != nil {
			t.Fatal("live setup failed")
		}
		gate := interpretationDirectionGate{source: source, target: turn.target}
		heard := make(chan bool, 1)
		go func() {
			_ = conn.SetReadDeadline(time.Now().Add(10 * time.Second))
			for {
				_, raw, err := conn.ReadMessage()
				if err != nil {
					heard <- false
					return
				}
				for _, frame := range gate.accept(raw) {
					for _, event := range interpretationAudioEvents(frame, source, turn.target) {
						b, _ := base64.StdEncoding.DecodeString(event["data"])
						for j := 1; j < len(b); j += 2 {
							if b[j] > 3 && b[j] < 252 {
								heard <- true
								return
							}
						}
					}
				}
			}
		}()
		pcm = append(pcm, make([]byte, 5*speakerPCMSecond)...)
		for len(pcm) > 0 {
			n := min(1280, len(pcm))
			_ = conn.SetWriteDeadline(time.Now().Add(2 * time.Second))
			if conn.WriteJSON(map[string]any{"realtimeInput": map[string]any{"audio": map[string]any{"data": pcm[:n], "mimeType": "audio/pcm;rate=16000"}}}) != nil {
				break
			}
			pcm = pcm[n:]
			time.Sleep(40 * time.Millisecond)
		}
		conn.Close()
		if !<-heard {
			t.Errorf("sample %d: no confirmed audible output", i)
		}
	}
}
