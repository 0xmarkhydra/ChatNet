package main

import "testing"

func TestInterpretationDirectionGate(t *testing.T) {
	audio := []byte(`{"serverContent":{"modelTurn":{"parts":[{"inlineData":{"mimeType":"audio/pcm;rate=24000","data":"AQI="}}]}}}`)
	english := []byte(`{"serverContent":{"inputTranscription":{"text":"Hello","languageCode":"en-US"}}}`)
	vietnamese := []byte(`{"serverContent":{"inputTranscription":{"text":"Xin chao","languageCode":"vi"}}}`)
	end := []byte(`{"serverContent":{"turnComplete":true}}`)
	forward := interpretationDirectionGate{source: "en", target: "vi"}
	reverse := interpretationDirectionGate{source: "vi", target: "en"}
	for _, gate := range []*interpretationDirectionGate{&forward, &reverse} {
		if got := gate.accept(audio); len(got) != 0 {
			t.Fatal("unconfirmed audio leaked")
		}
	}
	if got := forward.accept(english); len(got) != 2 {
		t.Fatal("expected buffered audio and input")
	}
	if got := reverse.accept(english); len(got) != 0 {
		t.Fatal("wrong direction input leaked")
	}
	if got := reverse.accept(audio); len(got) != 0 {
		t.Fatal("wrong direction audio leaked")
	}
	forward.accept(end)
	reverse.accept(end)
	if got := reverse.accept(vietnamese); len(got) != 1 {
		t.Fatal("next speaker not accepted")
	}
	if got := reverse.accept(audio); len(got) != 1 {
		t.Fatal("confirmed audio blocked")
	}
}

func TestInterpretationDirectionGateBoundsAndReset(t *testing.T) {
	g := interpretationDirectionGate{source: "en", target: "vi"}
	unknown := []byte(`{"serverContent":{"outputTranscription":{"text":"Hello"}}}`)
	for i := 0; i < 1000; i++ {
		if len(g.accept(unknown)) != 0 {
			t.Fatal("unconfirmed output leaked")
		}
	}
	if len(g.pending) > 128 || g.bytes > 512*1024 {
		t.Fatal("pending buffer unbounded")
	}
	g.accept([]byte(`{"serverContent":{"turnComplete":true}}`))
	if len(g.pending) != 0 || g.bytes != 0 || g.decision != 0 {
		t.Fatal("boundary did not reset")
	}
}
