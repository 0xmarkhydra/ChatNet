package httpx

import (
	"encoding/json"
	"fmt"
	"os"
	"testing"
)

func TestEntityEnvelopeFixture(t *testing.T) {
	data, err := os.ReadFile("../../../testdata/entity-envelope.json")
	if err != nil {
		t.Fatal(err)
	}
	var fixture struct {
		Steps []struct {
			Action  string                     `json:"action"`
			Payload map[string]json.RawMessage `json:"payload"`
			List    []int64                    `json:"list"`
		} `json:"steps"`
	}
	if err := json.Unmarshal(data, &fixture); err != nil || len(fixture.Steps) == 0 {
		t.Fatalf("invalid fixture: %v", err)
	}
	for _, step := range fixture.Steps {
		switch step.Action {
		case "apply", "reject":
			var schema string
			if err := json.Unmarshal(step.Payload["schema"], &schema); err != nil || schema != "chatnet.entities.v1" {
				t.Fatalf("invalid schema: %v", err)
			}
			var objects map[string]map[string]struct {
				ID      int64 `json:"id"`
				Version int64 `json:"version"`
			}
			if raw := step.Payload["object"]; raw != nil {
				if err := json.Unmarshal(raw, &objects); err != nil {
					t.Fatal(err)
				}
			}
			valid := true
			for _, group := range objects {
				for key, row := range group {
					if key != fmt.Sprint(row.ID) || row.ID < 1 || row.Version < 1 {
						valid = false
					}
				}
			}
			if valid != (step.Action == "apply") {
				t.Fatalf("unexpected object validity for %s", step.Action)
			}
		case "error":
			for _, key := range []string{"error", "code", "requestId"} {
				if step.Payload[key] == nil {
					t.Fatalf("missing error field %s", key)
				}
			}
		case "resync":
			if string(step.Payload["scope"]) != `"all"` {
				t.Fatal("expected full resync")
			}
		default:
			t.Fatalf("unknown action %s", step.Action)
		}
	}
}
