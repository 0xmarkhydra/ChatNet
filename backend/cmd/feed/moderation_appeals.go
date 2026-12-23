package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type moderationDecision struct {
	ID               int64      `json:"id"`
	TargetType       string     `json:"targetType"`
	TargetID         int64      `json:"targetId"`
	Reason           string     `json:"reason"`
	CreatedAt        time.Time  `json:"createdAt"`
	AppealDeadline   time.Time  `json:"appealDeadline"`
	AppealReason     *string    `json:"appealReason,omitempty"`
	AppealAt         *time.Time `json:"appealAt,omitempty"`
	AppealState      *string    `json:"appealState,omitempty"`
	AppealReviewedAt *time.Time `json:"appealReviewedAt,omitempty"`
	RestoredAt       *time.Time `json:"restoredAt,omitempty"`
}

const moderationDecisionColumns = `id,target_type,target_id,reason,created_at,created_at+INTERVAL '30 days',appeal_reason,appeal_at,appeal_state,appeal_reviewed_at,restored_at`

func scanModerationDecision(row interface{ Scan(...any) error }) (moderationDecision, error) {
	var v moderationDecision
	e := row.Scan(&v.ID, &v.TargetType, &v.TargetID, &v.Reason, &v.CreatedAt, &v.AppealDeadline, &v.AppealReason, &v.AppealAt, &v.AppealState, &v.AppealReviewedAt, &v.RestoredAt)
	return v, e
}
func validModerationReason(s string) bool {
	return utf8.ValidString(s) && utf8.RuneCountInString(s) >= 1 && utf8.RuneCountInString(s) <= 1000 && !strings.ContainsRune(s, 0)
}
func moderationJSON(w http.ResponseWriter, r *http.Request, v any) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8*1024))
	d.DisallowUnknownFields()
	if d.Decode(v) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return false
	}
	return true
}
func moderationDecisionError(w http.ResponseWriter, e error) {
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 404, "decision not found")
		return
	}
	httpx.Error(w, 503, "moderation unavailable")
}
func (s *server) mountModerationAppeals(mux *http.ServeMux) {
	for pattern, h := range map[string]http.HandlerFunc{
		"GET /api/feed/moderation/decisions":              s.myModerationDecisions,
		"GET /api/feed/moderation/decisions/{id}":         s.myModerationDecision,
		"POST /api/feed/moderation/decisions/{id}/appeal": s.submitModerationAppeal,
		"GET /api/feed/moderation/appeals":                s.moderationAppealQueue,
		"PATCH /api/feed/moderation/appeals/{id}":         s.resolveModerationAppeal,
	} {
		mux.Handle(pattern, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
}
func moderationTarget(kind string) (string, string, bool) {
	switch kind {
	case "post":
		return "posts", "moderation_removed_at", true
	case "comment":
		return "comments", "moderation_removed_at", true
	case "story":
		return "stories", "moderation_removed_at", true
	case "place_review":
		return "place_reviews", "removed_at", true
	case "product":
		return "market_products", "moderation_removed_at", true
	}
	return "", "", false
}
func hideModeratedContent(ctx context.Context, tx pgx.Tx, kind string, target, moderator int64, reason string) (int64, error) {
	table, col, ok := moderationTarget(kind)
	if !ok {
		return 0, errors.New("unsupported content type")
	}
	var author int64
	ownerCol := "user_id"
	if kind == "product" {
		ownerCol = "seller_id"
	}
	// The statement is built exclusively from the internal allowlist above.
	e := tx.QueryRow(ctx, "UPDATE "+table+" SET "+col+"=NOW() WHERE id=$1 AND "+col+" IS NULL RETURNING "+ownerCol, target).Scan(&author)
	if errors.Is(e, pgx.ErrNoRows) {
		return 0, nil
	}
	if e != nil {
		return 0, e
	}
	_, e = tx.Exec(ctx, "INSERT INTO moderation_decisions(target_type,target_id,author_id,moderator_id,reason) VALUES($1,$2,$3,$4,$5)", kind, target, author, moderator, reason)
	return author, e
}
func (s *server) myModerationDecision(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	v, e := scanModerationDecision(s.db.QueryRow(r.Context(), "SELECT "+moderationDecisionColumns+" FROM moderation_decisions WHERE id=$1 AND author_id=$2", id, c.UserID))
	if e != nil {
		moderationDecisionError(w, e)
		return
	}
	httpx.JSON(w, 200, v)
}
func (s *server) myModerationDecisions(w http.ResponseWriter, r *http.Request) {
	s.listModerationDecisions(w, r, false)
}
func (s *server) moderationAppealQueue(w http.ResponseWriter, r *http.Request) {
	s.listModerationDecisions(w, r, true)
}
func (s *server) listModerationDecisions(w http.ResponseWriter, r *http.Request, queue bool) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	before, limit, ok := marketPage(r)
	if !ok {
		httpx.Error(w, 400, "invalid pagination")
		return
	}
	status := "pending"
	if queue {
		allowed, e := s.isFeedModerator(r, c.UserID)
		if e != nil {
			moderationDecisionError(w, e)
			return
		}
		if !allowed {
			httpx.Error(w, 403, "moderation permission required")
			return
		}
		if raw := r.URL.Query().Get("status"); raw != "" {
			status = raw
		}
		if status != "pending" && status != "kept" && status != "restored" {
			httpx.Error(w, 400, "invalid status")
			return
		}
	}
	rows, e := s.db.Query(r.Context(), "SELECT "+moderationDecisionColumns+` FROM moderation_decisions
 WHERE id<$1 AND (($4 AND appeal_state=$5) OR (NOT $4 AND author_id=$2)) ORDER BY id DESC LIMIT $3`, before, c.UserID, limit+1, queue, status)
	if e != nil {
		moderationDecisionError(w, e)
		return
	}
	defer rows.Close()
	items := []moderationDecision{}
	for rows.Next() {
		v, e := scanModerationDecision(rows)
		if e != nil {
			moderationDecisionError(w, e)
			return
		}
		items = append(items, v)
	}
	if rows.Err() != nil {
		moderationDecisionError(w, rows.Err())
		return
	}
	var next *int64
	if len(items) > limit {
		items = items[:limit]
		next = &items[len(items)-1].ID
	}
	httpx.JSON(w, 200, map[string]any{"decisions": items, "nextBefore": next})
}
func (s *server) submitModerationAppeal(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in struct {
		Reason string `json:"reason"`
	}
	if !moderationJSON(w, r, &in) {
		return
	}
	in.Reason = strings.TrimSpace(in.Reason)
	if !validModerationReason(in.Reason) {
		httpx.Error(w, 400, "invalid appeal reason")
		return
	}
	tx, e := s.db.Begin(r.Context())
	if e != nil {
		moderationDecisionError(w, e)
		return
	}
	defer tx.Rollback(r.Context())
	var open bool
	e = tx.QueryRow(r.Context(), "SELECT appeal_at IS NULL AND restored_at IS NULL AND created_at>NOW()-INTERVAL '30 days' FROM moderation_decisions WHERE id=$1 AND author_id=$2 FOR UPDATE", id, c.UserID).Scan(&open)
	if e != nil {
		moderationDecisionError(w, e)
		return
	}
	if !open {
		httpx.Error(w, 409, "appeal unavailable")
		return
	}
	v, e := scanModerationDecision(tx.QueryRow(r.Context(), "UPDATE moderation_decisions SET appeal_reason=$2,appeal_at=NOW(),appeal_state='pending' WHERE id=$1 RETURNING "+moderationDecisionColumns, id, in.Reason))
	if e != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	httpx.JSON(w, 201, v)
}
func (s *server) resolveModerationAppeal(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in struct {
		Decision string `json:"decision"`
	}
	if !moderationJSON(w, r, &in) {
		return
	}
	if in.Decision != "keep" && in.Decision != "restore" {
		httpx.Error(w, 400, "decision must be keep or restore")
		return
	}
	ctx := r.Context()
	tx, e := s.db.Begin(ctx)
	if e != nil {
		moderationDecisionError(w, e)
		return
	}
	defer tx.Rollback(ctx)
	var reviewer int64
	if e = tx.QueryRow(ctx, "SELECT user_id FROM feed_moderators WHERE user_id=$1 FOR SHARE", c.UserID).Scan(&reviewer); e != nil {
		httpx.Error(w, 403, "moderation permission required")
		return
	}
	var original *int64
	var author, target int64
	var kind string
	var state *string
	e = tx.QueryRow(ctx, "SELECT moderator_id,author_id,target_type,target_id,appeal_state FROM moderation_decisions WHERE id=$1 FOR UPDATE", id).Scan(&original, &author, &kind, &target, &state)
	if e != nil {
		moderationDecisionError(w, e)
		return
	}
	if kind == "product" && author == reviewer {
		httpx.Error(w, 403, "moderation permission required")
		return
	}
	if state == nil || *state != "pending" {
		httpx.Error(w, 409, "appeal not pending")
		return
	}
	if original != nil && *original == reviewer {
		var count int64
		if e = tx.QueryRow(ctx, "SELECT count(*) FROM feed_moderators").Scan(&count); e != nil {
			moderationDecisionError(w, e)
			return
		}
		if count > 1 {
			httpx.Error(w, 403, "another moderator must review this appeal")
			return
		}
	}
	result := "kept"
	if in.Decision == "restore" {
		table, col, ok := moderationTarget(kind)
		if !ok {
			httpx.Error(w, 400, "unsupported content")
			return
		}
		tag, e := tx.Exec(ctx, "UPDATE "+table+" SET "+col+"=NULL WHERE id=$1 AND "+col+" IS NOT NULL", target)
		if e != nil {
			moderationDecisionError(w, e)
			return
		}
		if tag.RowsAffected() != 1 {
			httpx.Error(w, 409, "content no longer available")
			return
		}
		result = "restored"
	}
	v, e := scanModerationDecision(tx.QueryRow(ctx, `UPDATE moderation_decisions SET appeal_state=$2,appeal_reviewer=$3,appeal_reviewed_at=NOW(),
 restored_at=CASE WHEN $2='restored' THEN NOW() ELSE restored_at END, read_at=NULL,dismissed_at=NULL WHERE id=$1 RETURNING `+moderationDecisionColumns, id, result, reviewer))
	if e != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	s.publishFeedNotificationUpdate(ctx, []int64{author})
	httpx.JSON(w, 200, v)
}
