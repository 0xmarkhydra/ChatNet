package contacts

import (
	"strconv"
	"time"
)

// FriendConnection is the existing viewer-projected contact response shape.
type FriendConnection struct {
	ID                 int64     `json:"id"`
	Username           string    `json:"username"`
	DisplayName        string    `json:"displayName"`
	Online             bool      `json:"online"`
	OfflineSince       int64     `json:"offlineSince,omitempty"`
	Status             string    `json:"status"`
	Direction          string    `json:"direction,omitempty"`
	BlockedByMe        bool      `json:"blockedByMe,omitempty"`
	BlockedByOther     bool      `json:"blockedByOther,omitempty"`
	UpdatedAt          time.Time `json:"updatedAt"`
	MutualFriendsCount *int64    `json:"mutualFriendsCount,omitempty"`
}

// PresenceState is the wire state for a contact whose presence was already projected.
type PresenceState struct {
	ExpiresAt    string `json:"expiresAt"`
	OfflineSince int64  `json:"offlineSince"`
	Online       bool   `json:"online"`
}

// PresenceStates only encodes rows that have already been filtered
// and projected for the requesting viewer.
func PresenceStates(friends []FriendConnection, expires string) map[string]PresenceState {
	state := make(map[string]PresenceState, len(friends))
	for _, friend := range friends {
		state["presence:"+strconv.FormatInt(friend.ID, 10)] = PresenceState{
			ExpiresAt: expires, OfflineSince: friend.OfflineSince, Online: friend.Online,
		}
	}
	return state
}
