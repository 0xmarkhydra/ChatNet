package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// Poll mutation follows the parent-before-activity lock ordering of votes.
func (s *server) changeGroupPoll(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	roomID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	pollID, ok := parseID(w, r.PathValue("activityId"))
	if !ok {
		return
	}
	closePoll := strings.HasSuffix(r.URL.Path, "/close")
	var option string
	if !closePoll {
		var body struct {
			Option string `json:"option"`
		}
		if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&body) != nil {
			httpx.Error(w, 400, "invalid option")
			return
		}
		option = strings.TrimSpace(body.Option)
		if option == "" || utf8.RuneCountInString(option) > 120 {
			httpx.Error(w, 400, "invalid option")
			return
		}
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 500, "cannot update poll")
		return
	}
	defer tx.Rollback(ctx)
	role, cfg, err := groupGovernanceTx(ctx, tx, roomID, claims.UserID, true)
	if err != nil {
		httpx.Error(w, 403, "not a group member")
		return
	}
	var raw []byte
	var creatorID int64
	var closed bool
	var closesAt *time.Time
	err = tx.QueryRow(ctx, `SELECT options,COALESCE(creator_id,0),poll_closed_at IS NOT NULL,poll_closes_at
 FROM group_activities a WHERE id=$1 AND conversation_id=$2 AND kind='poll'
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$3 AND b.blocked_id=a.creator_id) OR (b.blocked_id=$3 AND b.blocker_id=a.creator_id)) FOR UPDATE`, pollID, roomID, claims.UserID).Scan(&raw, &creatorID, &closed, &closesAt)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "poll not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot update poll")
		return
	}
	closed = closed || (closesAt != nil && !closesAt.After(time.Now()))
	if closePoll {
		if creatorID != claims.UserID && role != "owner" && role != "admin" {
			httpx.Error(w, 403, "poll creator or admin required")
			return
		}
		if closed {
			httpx.JSON(w, 200, map[string]any{"activityId": pollID, "closed": true})
			return
		}
		_, err = tx.Exec(ctx, "UPDATE group_activities SET poll_closed_at=NOW() WHERE id=$1", pollID)
	} else {
		if !groupPermission(role, cfg, "send") {
			httpx.Error(w, 403, "group send permission required")
			return
		}
		if closed {
			httpx.Error(w, 409, "poll closed")
			return
		}
		var options []string
		if json.Unmarshal(raw, &options) != nil {
			httpx.Error(w, 500, "cannot update poll")
			return
		}
		if len(options) >= 10 {
			httpx.Error(w, 409, "poll option limit")
			return
		}
		for _, existing := range options {
			if strings.EqualFold(existing, option) {
				httpx.Error(w, 409, "duplicate option")
				return
			}
		}
		options = append(options, option)
		raw, err = json.Marshal(options)
		if err == nil {
			_, err = tx.Exec(ctx, "UPDATE group_activities SET options=$2 WHERE id=$1", pollID, raw)
		}
	}
	if err != nil {
		httpx.Error(w, 500, "cannot update poll")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 500, "cannot update poll")
		return
	}
	s.publishConversationEvent(ctx, s.memberIDs(ctx, roomID), realtimeEvent{Type: "group.activity", ConversationID: roomID})
	if closePoll {
		httpx.JSON(w, 200, map[string]any{"activityId": pollID, "closed": true})
		return
	}
	var options []string
	_ = json.Unmarshal(raw, &options)
	httpx.JSON(w, 200, map[string]any{"activityId": pollID, "options": options})
}
