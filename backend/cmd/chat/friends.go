package main

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

type friendConnection struct {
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

func orderedUserPair(a, b int64) (int64, int64) {
	if a < b {
		return a, b
	}
	return b, a
}

func (s *server) friendConnectionFor(ctx context.Context, userID, otherID int64) (friendConnection, error) {
	row, err := s.friends().connection(ctx, userID, otherID)
	if err != nil {
		return friendConnection{}, err
	}
	item := row.friendConnection
	item.Online = row.ShowOnline && s.redis.Exists(ctx, presenceKey(otherID)).Val() > 0
	item.Direction = row.directionFor(userID)
	return item, nil
}

const friendPresenceBatchSize = 128

func (s *server) fillListedFriendPresence(ctx context.Context, items []friendConnection, eligible []int) {
	for start := 0; start < len(eligible) && ctx.Err() == nil; start += friendPresenceBatchSize {
		indices := eligible[start:min(start+friendPresenceBatchSize, len(eligible))]
		// One round trip per batch keeps each friend's online flag and last
		// offline time from the same moment.
		pipe := s.redis.Pipeline()
		online := make([]*redis.IntCmd, len(indices))
		sinceKeys := make([]string, len(indices))
		for i, idx := range indices {
			key := presenceKey(items[idx].ID)
			online[i] = pipe.Exists(ctx, key)
			sinceKeys[i] = key + ":offlineSince"
		}
		// MGET returns nil for missing or non-string values; keep EXISTS
		// separate so all Redis key types retain the online semantics.
		since := pipe.MGet(ctx, sinceKeys...)
		_, err := pipe.Exec(ctx)
		var replyErr redis.Error
		if ctx.Err() != nil || (err != nil && !errors.As(err, &replyErr)) {
			continue
		}
		var values []interface{}
		if since.Err() == nil {
			values = since.Val()
		} else if len(indices) > 1 && errors.As(since.Err(), &replyErr) {
			// A multi-key reply error (for example, one disallowed key)
			// must not mask other keys' independent results.
			fallback := s.redis.Pipeline()
			commands := make([]*redis.SliceCmd, len(indices))
			for i, key := range sinceKeys {
				commands[i] = fallback.MGet(ctx, key)
			}
			_, fallbackErr := fallback.Exec(ctx)
			if ctx.Err() != nil || (fallbackErr != nil && !errors.As(fallbackErr, &replyErr)) {
				continue
			}
			values = make([]interface{}, len(indices))
			for i, command := range commands {
				if raw, ok := firstString(command); ok {
					values[i] = raw
				}
			}
		}
		for i, idx := range indices {
			item := &items[idx]
			item.Online = online[i].Err() == nil && online[i].Val() > 0
			if i < len(values) && !item.Online {
				if raw, ok := values[i].(string); ok {
					item.OfflineSince, _ = strconv.ParseInt(raw, 10, 64)
				}
			}
		}
	}
}

func firstString(cmd *redis.SliceCmd) (string, bool) {
	if cmd.Err() != nil || len(cmd.Val()) == 0 {
		return "", false
	}
	raw, ok := cmd.Val()[0].(string)
	return raw, ok
}

func (s *server) listFriends(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.friends().accepted(r.Context(), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load friends")
		return
	}
	// Presence stays hidden when either side blocked the other.
	s.respondWithPresence(w, r, rows, "friends", func(row friendRow) bool {
		return !row.BlockedByMe && !row.BlockedByOther && row.ShowOnline
	}, claims.UserID)
}

func (s *server) listFriendRequests(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.friends().pending(r.Context(), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load friend requests")
		return
	}
	s.respondWithPresence(w, r, rows, "requests", func(row friendRow) bool { return row.ShowOnline }, claims.UserID)
}

func (s *server) respondWithPresence(w http.ResponseWriter, r *http.Request, rows []friendRow, list string, showPresence func(friendRow) bool, userID int64) {
	items := make([]friendConnection, 0, len(rows))
	var eligible []int
	for _, row := range rows {
		if showPresence(row) {
			eligible = append(eligible, len(items))
		}
		item := row.friendConnection
		item.Direction = row.directionFor(userID)
		items = append(items, item)
	}
	s.fillListedFriendPresence(r.Context(), items, eligible)
	page := make([]int64, 0, len(items))
	for _, item := range items {
		page = append(page, item.ID)
	}
	counts, err := database.MutualFriendsCounts(r.Context(), s.db, userID, page)
	if err != nil {
		httpx.Error(w, 503, "cannot load mutual friends")
		return
	}
	for i := range items {
		items[i].MutualFriendsCount = counts[items[i].ID]
	}
	if r.Pattern == "GET /api/v1/entities/friends" || r.Pattern == "GET /api/v1/entities/friends/requests" {
		httpx.EntityList(w, "friendConnections", list, items, func(item friendConnection) int64 { return item.ID })
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) sendFriendRequest(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	otherID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if otherID == claims.UserID {
		httpx.Error(w, http.StatusBadRequest, "cannot add yourself")
		return
	}

	if !s.friends().userExists(r.Context(), otherID) {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	created, err := s.friends().request(r.Context(), claims.UserID, otherID, maxDailyFriendRequests)
	switch {
	case errors.Is(err, errFriendRequestLimit):
		httpx.Error(w, http.StatusTooManyRequests, err.Error())
		return
	case err != nil:
		httpx.Error(w, http.StatusServiceUnavailable, err.Error())
		return
	}

	item, err := s.friendConnectionFor(r.Context(), claims.UserID, otherID)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusForbidden, "cannot send friend request")
		} else {
			httpx.Error(w, http.StatusInternalServerError, "cannot load friend request")
		}
		return
	}
	if created {
		s.publishConversationEvent(r.Context(), []int64{claims.UserID, otherID}, realtimeEvent{Type: "friend.updated"})
		s.sendPushAsync([]int64{otherID}, onesignalx.Notification{
			Title:      "ChatNet",
			MessageKey: "friend.request", Args: []string{claims.Username},
			URL:  "https://chat.codelocal.cloud/?tab=contacts",
			Data: map[string]any{"type": "friend.request", "userId": claims.UserID},
		})
	}
	httpx.JSON(w, http.StatusOK, item)
}

func (s *server) acceptFriendRequest(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	otherID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	accepted, err := s.friends().accept(r.Context(), claims.UserID, otherID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot accept friend request")
		return
	}
	if !accepted {
		httpx.Error(w, http.StatusNotFound, "incoming friend request not found")
		return
	}

	item, err := s.friendConnectionFor(r.Context(), claims.UserID, otherID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load friend")
		return
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID, otherID}, realtimeEvent{Type: "friend.updated"})
	s.sendPushAsync([]int64{otherID}, onesignalx.Notification{
		Title:      "ChatNet",
		MessageKey: "friend.accepted", Args: []string{claims.Username},
		URL:  "https://chat.codelocal.cloud/?tab=contacts",
		Data: map[string]any{"type": "friend.accepted", "userId": claims.UserID},
	})
	httpx.JSON(w, http.StatusOK, item)
}

func (s *server) removeFriendConnection(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	otherID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if otherID == claims.UserID {
		httpx.Error(w, http.StatusBadRequest, "invalid friend")
		return
	}

	direction := r.URL.Query().Get("direction")
	if direction != "" && direction != "incoming" && direction != "outgoing" && direction != "accepted" {
		httpx.Error(w, http.StatusBadRequest, "invalid request direction")
		return
	}
	removed, err := s.friends().remove(r.Context(), claims.UserID, otherID, direction)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot remove friend connection")
		return
	}
	if direction != "" && !removed {
		httpx.Error(w, http.StatusConflict, "Lời mời đã thay đổi. Vui lòng kiểm tra lại.")
		return
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID, otherID}, realtimeEvent{Type: "friend.updated"})
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true, "userId": otherID})
}
