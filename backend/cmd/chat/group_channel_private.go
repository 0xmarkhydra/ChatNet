package main

import (
	"context"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func channelVisible(ctx context.Context, q interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, room, channel, viewer int64) bool {
	ok, err := channelVisibleResult(ctx, q, room, channel, viewer)
	return err == nil && ok
}

func channelVisibleResult(ctx context.Context, q interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, room, channel, viewer int64) (bool, error) {
	var ok bool
	err := q.QueryRow(ctx, "SELECT chat_channel_visible($1,$2,$3)", room, channel, viewer).Scan(&ok)
	return ok, err
}
func (s *server) groupChannelVisible(ctx context.Context, room, channel, viewer int64) bool {
	if channel == 0 {
		return true
	}
	return channelVisible(ctx, s.db, room, channel, viewer)
}
func (s *server) channelRecipients(ctx context.Context, room, channel int64, candidates []int64) []int64 {
	if channel == 0 {
		return candidates
	}
	rows, e := s.db.Query(ctx, "SELECT cm.user_id FROM conversation_members cm WHERE cm.conversation_id=$1 AND cm.user_id=ANY($3::bigint[]) AND chat_channel_visible($1,$2,cm.user_id)", room, channel, candidates)
	if e != nil {
		return nil
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if rows.Scan(&id) != nil {
			return nil
		}
		ids = append(ids, id)
	}
	if rows.Err() != nil {
		return nil
	}
	return ids
}
func (s *server) channelForMessage(ctx context.Context, id int64) (int64, bool) {
	channel, err := s.channelForMessageResult(ctx, id)
	return channel, err == nil
}

func (s *server) channelForMessageResult(ctx context.Context, id int64) (int64, error) {
	var channel int64
	err := s.db.QueryRow(ctx, "SELECT COALESCE(channel_id,0) FROM messages WHERE id=$1", id).Scan(&channel)
	return channel, err
}
func (s *server) listPrivateChannelMembers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	channel, ok := channelPathID(w, r, false)
	if !ok {
		return
	}
	if !s.groupChannelVisible(r.Context(), room, channel, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	rows, e := s.db.Query(r.Context(), `SELECT cm.user_id FROM group_channels gc JOIN conversation_members cm ON cm.conversation_id=gc.conversation_id
 WHERE gc.id=$2 AND gc.conversation_id=$1 AND gc.deleted_at IS NULL AND gc.private
 AND chat_channel_visible($1,$2,$3) AND chat_channel_visible($1,$2,cm.user_id) ORDER BY cm.user_id`, room, channel, claims.UserID)
	if e != nil {
		httpx.Error(w, 503, "channel unavailable")
		return
	}
	defer rows.Close()
	members := []int64{}
	for rows.Next() {
		var id int64
		if rows.Scan(&id) != nil {
			httpx.Error(w, 503, "channel unavailable")
			return
		}
		members = append(members, id)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "channel unavailable")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"memberIds": members, "ownerAlwaysVisible": true})
}
func (s *server) changePrivateChannelMember(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	channel, ok := channelPathID(w, r, false)
	if !ok {
		return
	}
	target, ok := parseID(w, r.PathValue("userId"))
	if !ok {
		return
	}
	ctx := r.Context()
	tx, e := s.db.Begin(ctx)
	if e != nil {
		httpx.Error(w, 503, "channel unavailable")
		return
	}
	defer tx.Rollback(ctx)
	role, cfg, e := groupGovernanceTx(ctx, tx, room, claims.UserID, true)
	if e != nil || !channelVisible(ctx, tx, room, channel, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	if !canEditCommunityProfile(role, cfg) {
		httpx.Error(w, 403, "channel edit permission required")
		return
	}
	var private bool
	if e = tx.QueryRow(ctx, "SELECT private FROM group_channels WHERE id=$1 AND conversation_id=$2 AND deleted_at IS NULL FOR UPDATE", channel, room).Scan(&private); e != nil || !private {
		httpx.Error(w, 404, "channel not found")
		return
	}
	var targetRole string
	if e = tx.QueryRow(ctx, "SELECT role FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, target).Scan(&targetRole); e != nil {
		httpx.Error(w, 404, "group member not found")
		return
	}
	if targetRole == "owner" && r.Method == http.MethodDelete {
		httpx.Error(w, 400, "group owner always has access")
		return
	}
	if r.Method == http.MethodPut {
		_, e = tx.Exec(ctx, "INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3) ON CONFLICT DO NOTHING", channel, room, target)
	} else {
		_, e = tx.Exec(ctx, "DELETE FROM group_channel_members WHERE channel_id=$1 AND conversation_id=$2 AND user_id=$3", channel, room, target)
	}
	if e != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "channel unavailable")
		return
	}
	// A generic invalidation goes only to the affected member plus current viewers.
	// The removed member is not given the private channel identifier or content.
	recipients := s.channelRecipients(ctx, room, channel, s.memberIDs(ctx, room))
	recipients = append(recipients, target)
	s.publishConversationEvent(ctx, recipients, realtimeEvent{Type: "conversation.updated", ConversationID: room})
	w.WriteHeader(204)
}
