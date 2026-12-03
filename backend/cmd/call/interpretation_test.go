package main

import (
	"net/http/httptest"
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
