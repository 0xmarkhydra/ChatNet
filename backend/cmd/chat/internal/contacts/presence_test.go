package contacts

import (
	"encoding/json"
	"slices"
	"testing"
)

func TestPresenceProjectionContract(t *testing.T) {
	const expiry = "2026-01-01T00:01:00Z"
	rows := []FriendConnection{
		{ID: 1, Username: "fixture-one", Online: true},
		{ID: 2, DisplayName: "fixture-two", OfflineSince: 1700000000},
		{ID: 9007199254740991, Username: "projected-with-no-presence"},
	}
	before := slices.Clone(rows)
	got := PresenceStates(rows, expiry)
	wire, err := json.Marshal(got)
	if err != nil {
		t.Fatal(err)
	}
	want := `{"presence:1":{"expiresAt":"2026-01-01T00:01:00Z","offlineSince":0,"online":true},"presence:2":{"expiresAt":"2026-01-01T00:01:00Z","offlineSince":1700000000,"online":false},"presence:9007199254740991":{"expiresAt":"2026-01-01T00:01:00Z","offlineSince":0,"online":false}}`
	if string(wire) != want {
		t.Fatal("presence wire projection changed")
	}
	if !slices.Equal(rows, before) {
		t.Fatal("presence projection mutated input")
	}
}

func TestPresenceProjectionEmptyAndRepeatedKey(t *testing.T) {
	if got := PresenceStates(nil, "fixture"); got == nil || len(got) != 0 {
		t.Fatal("nil input must produce a non-nil empty state")
	}
	got := PresenceStates([]FriendConnection{{ID: 12, Online: true}, {ID: 12, OfflineSince: 5}}, "fixture")
	if len(got) != 1 || got["presence:12"] != (PresenceState{ExpiresAt: "fixture", OfflineSince: 5}) {
		t.Fatal("existing last-projection-wins contract changed")
	}
}
