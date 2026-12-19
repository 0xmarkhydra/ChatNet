package main

import "encoding/json"

// A fixed-target provider socket receives both languages. Do not forward
// unconfirmed audio from that socket until its input language matches the
// configured source. Pending output is bounded and discarded at a boundary.
type interpretationDirectionGate struct {
	source, target string
	decision       int // 0 unknown, 1 accepted, -1 rejected
	pending        [][]byte
	bytes          int
}

func (g *interpretationDirectionGate) accept(raw []byte) [][]byte {
	var envelope struct {
		ServerContent struct {
			Input        interpretationTranscript `json:"inputTranscription"`
			TurnComplete bool                     `json:"turnComplete"`
			Interrupted  bool                     `json:"interrupted"`
		} `json:"serverContent"`
	}
	if json.Unmarshal(raw, &envelope) != nil {
		return nil
	}
	c := envelope.ServerContent
	if c.Interrupted {
		confirmed := g.decision == 1
		g.decision, g.pending, g.bytes = 0, nil, 0
		if confirmed {
			// End the interrupted voice without forwarding stale audio or text.
			return [][]byte{[]byte(`{"serverContent":{"turnComplete":true}}`)}
		}
		return nil
	}
	if c.Input.Language != "" {
		if interpretationLanguageMatches(c.Input.Language, g.source) {
			g.decision = 1
		} else {
			g.decision, g.pending, g.bytes = -1, nil, 0
		}
	}
	var result [][]byte
	switch g.decision {
	case 1:
		result = append(g.pending, raw)
		g.pending, g.bytes = nil, 0
	case 0:
		if !c.TurnComplete && g.bytes+len(raw) <= 512*1024 && len(g.pending) < 128 {
			g.pending = append(g.pending, raw)
			g.bytes += len(raw)
		}
	}
	if c.TurnComplete {
		g.decision, g.pending, g.bytes = 0, nil, 0
	}
	return result
}
