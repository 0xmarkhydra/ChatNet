package main

import (
	"encoding/json"
	"fmt"
	"testing"

	contactsdomain "chatnet/cmd/chat/internal/contacts"
)

const presenceFixtureExpiry = "2026-01-01T00:01:00Z"

func presenceFixtureFriends(count int) []contactsdomain.FriendConnection {
	rows := make([]contactsdomain.FriendConnection, count)
	for i := range rows {
		rows[i] = contactsdomain.FriendConnection{ID: int64(count - i)}
		switch i % 3 {
		case 0:
			rows[i].Online = true
		case 1:
			rows[i].OfflineSince = int64(1700000000 + i)
			// Case 2 represents a projected row with no disclosed presence.
		}
	}
	return rows
}

func legacyContactPresenceStates(friends []contactsdomain.FriendConnection, expires string) map[string]any {
	state := map[string]any{}
	for _, friend := range friends {
		state[fmt.Sprintf("presence:%d", friend.ID)] = map[string]any{
			"online": friend.Online, "offlineSince": friend.OfflineSince, "expiresAt": expires,
		}
	}
	return state
}

func TestContactPresenceStateWireCompatibility(t *testing.T) {
	for _, n := range []int{0, 1, 100, 1000, 10000} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			friends := presenceFixtureFriends(n)
			if n > 1 {
				friends[n-1].ID = 1<<53 - 1
			}
			want, err := json.Marshal(legacyContactPresenceStates(friends, presenceFixtureExpiry))
			if err != nil {
				t.Fatal(err)
			}
			got, err := json.Marshal(contactsdomain.PresenceStates(friends, presenceFixtureExpiry))
			if err != nil || string(got) != string(want) {
				t.Fatalf("presence state differs for %d already projected rows: %v", n, err)
			}
		})
	}
}

func BenchmarkContactPresenceState(b *testing.B) {
	for _, n := range []int{0, 1, 100, 1000, 10000} {
		friends := presenceFixtureFriends(n)
		b.Run(fmt.Sprintf("legacy/%d", n), func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				data, err := json.Marshal(legacyContactPresenceStates(friends, presenceFixtureExpiry))
				if err != nil || len(data) == 0 {
					b.Fatal("legacy encode failed", err)
				}
			}
		})
		b.Run(fmt.Sprintf("typed/%d", n), func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				data, err := json.Marshal(contactsdomain.PresenceStates(friends, presenceFixtureExpiry))
				if err != nil || len(data) == 0 {
					b.Fatal("typed encode failed", err)
				}
			}
		})
	}
}
