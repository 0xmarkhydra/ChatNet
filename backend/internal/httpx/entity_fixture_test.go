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
			valid := validFixtureMembership(step.Payload) && validFixtureRemovals(step.Payload)
			for _, group := range objects {
				for key, row := range group {
					if key != fmt.Sprint(row.ID) || row.ID < 1 || row.ID > 1<<53-1 || row.Version < 1 || row.Version > 1<<53-1 {
						valid = false
					}
				}
			}
			if valid != (step.Action == "apply") {
				t.Fatalf("unexpected envelope validity for %s", step.Action)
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

// Check shared list shape only. Referential completeness and revision ordering
// require a session store and are exercised by the Web and Dart fixture readers.
func validFixtureMembership(payload map[string]json.RawMessage) bool {
	var has map[string][]int64
	if raw := payload["has"]; raw != nil {
		if json.Unmarshal(raw, &has) != nil || has == nil {
			return false
		}
		for _, ids := range has {
			if !validFixtureIDs(ids) {
				return false
			}
		}
	}
	var changes map[string]map[string][]int64
	if raw := payload["changes"]; raw != nil {
		if json.Unmarshal(raw, &changes) != nil || changes == nil {
			return false
		}
		for key, delta := range changes {
			if _, exists := has[key]; exists || len(delta) != 1 {
				return false
			}
			for op, ids := range delta {
				if (op != "append" && op != "prepend" && op != "remove") || !validFixtureIDs(ids) {
					return false
				}
			}
		}
	}
	return true
}

func validFixtureIDs(ids []int64) bool {
	if ids == nil {
		return false
	}
	seen := make(map[int64]struct{}, len(ids))
	for _, id := range ids {
		if _, exists := seen[id]; exists || id < 1 || id > 1<<53-1 {
			return false
		}
		seen[id] = struct{}{}
	}
	return true
}

func validFixtureRemovals(payload map[string]json.RawMessage) bool {
	raw, exists := payload["removed"]
	if !exists {
		return true
	}
	var groups map[string][]struct {
		ID      int64 `json:"id"`
		Version int64 `json:"version"`
	}
	if json.Unmarshal(raw, &groups) != nil || groups == nil {
		return false
	}
	for _, rows := range groups {
		if rows == nil {
			return false
		}
		for _, row := range rows {
			if row.ID < 1 || row.ID > 1<<53-1 || row.Version < 1 || row.Version > 1<<53-1 {
				return false
			}
		}
	}
	return true
}
