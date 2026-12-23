package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const maxDailyMessageReports = 10

func (s *server) reportMessage(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	target, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var input struct {
		Reason    string  `json:"reason"`
		Encrypted bool    `json:"encrypted"`
		DeviceID  string  `json:"deviceId"`
		Consent   bool    `json:"consent"`
		Content   *string `json:"content"`
	}
	dec := json.NewDecoder(http.MaxBytesReader(w, r.Body, 24<<10))
	dec.DisallowUnknownFields()
	if dec.Decode(&input) != nil || dec.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid report")
		return
	}
	input.Reason = strings.TrimSpace(input.Reason)
	if !utf8.ValidString(input.Reason) || utf8.RuneCountInString(input.Reason) < 1 || utf8.RuneCountInString(input.Reason) > 500 {
		httpx.Error(w, 400, "invalid report reason")
		return
	}
	if input.Encrypted {
		if !mlsRelayUUID.MatchString(input.DeviceID) || input.Content != nil && (!input.Consent || !utf8.ValidString(*input.Content) || len(*input.Content) > 4000) {
			httpx.Error(w, 400, "invalid encrypted report or consent")
			return
		}
	} else if input.Content != nil || input.Consent || input.DeviceID != "" {
		httpx.Error(w, 400, "invalid report")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:message-report:' || $1::bigint::text,0))`, claims.UserID); err != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	var exists bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM message_reports WHERE reporter_id=$1 AND encrypted=$2 AND target_id=$3)", claims.UserID, input.Encrypted, target).Scan(&exists); err != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	if exists {
		httpx.JSON(w, 200, map[string]string{"status": "received"})
		return
	}
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:message-report-review:' || $1::boolean::text || ':' || $2::bigint::text,0))`, input.Encrypted, target); err != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	var sender, room int64
	snapshot := ""
	attachments := []byte("[]")
	unlocked := s.isChatLockUnlocked(ctx, claims)
	if input.Encrypted {
		err = tx.QueryRow(ctx, `SELECT e.sender_user_id,e.conversation_id FROM e2ee_mls_events e
 JOIN conversation_members cm ON cm.conversation_id=e.conversation_id AND cm.user_id=$2
 JOIN e2ee_devices d ON d.user_id=cm.user_id AND d.id=$3::uuid AND d.revoked_at IS NULL
 WHERE e.id=$1 AND e.event_type='application' AND (cm.locked_at IS NULL OR $4::boolean)
 FOR SHARE OF e`, target, claims.UserID, input.DeviceID, unlocked).Scan(&sender, &room)
		if input.Content != nil {
			snapshot = *input.Content
		}
	} else {
		err = tx.QueryRow(ctx, `SELECT m.user_id,m.conversation_id,m.text,COALESCE((
 SELECT jsonb_agg(jsonb_build_object('name',a.original_name,'kind',a.kind,'contentType',a.content_type,'sizeBytes',a.size_bytes) ORDER BY a.position,a.id)
 FROM message_attachments a WHERE a.message_id=m.id),'[]'::jsonb)
 FROM active_chat_messages m JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 WHERE m.id=$1 AND m.deleted_at IS NULL AND m.id>cm.cleared_through_message_id
 AND (cm.locked_at IS NULL OR $3::boolean) AND (c.saved_owner_id IS NULL OR c.saved_owner_id=$2)
 AND (m.channel_id IS NULL OR EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.deleted_at IS NULL))
 AND (c.type='direct' OR NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id)))
 FOR SHARE OF m`, target, claims.UserID, unlocked).Scan(&sender, &room, &snapshot, &attachments)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "message not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	if sender == claims.UserID {
		httpx.Error(w, 400, "cannot report yourself")
		return
	}
	var count int
	if err = tx.QueryRow(ctx, "SELECT count(*) FROM message_reports WHERE reporter_id=$1 AND created_at>NOW()-interval '24 hours'", claims.UserID).Scan(&count); err != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	if count >= maxDailyMessageReports {
		httpx.Error(w, 429, "daily report limit reached")
		return
	}
	_, err = tx.Exec(ctx, `INSERT INTO message_reports(reporter_id,reported_user_id,conversation_id,target_id,encrypted,consent,reason,snapshot,snapshot_attachments)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9::jsonb)`, claims.UserID, sender, room, target, input.Encrypted, input.Encrypted && input.Content != nil && input.Consent, input.Reason, snapshot, string(attachments))
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot report message")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 201, map[string]string{"status": "received"})
}
