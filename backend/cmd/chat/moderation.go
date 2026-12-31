package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5"
)

const (
	maxDailyFriendRequests = 30
	maxDailyUserReports    = 10
)

// blockedPair is the source-of-truth privacy check for chat discovery and
// direct contact. Direction does not matter for visibility/contact.
func (s *server) blockedPair(ctx context.Context, a, b int64) (bool, error) {
	var blocked bool
	err := s.db.QueryRow(ctx, `
		SELECT EXISTS(
			SELECT 1 FROM user_blocks
			WHERE (blocker_id=$1 AND blocked_id=$2)
			   OR (blocker_id=$2 AND blocked_id=$1)
		)`, a, b).Scan(&blocked)
	return blocked, err
}

// Pair visibility is symmetric although blocks are stored directionally.
func (s *server) visibleRecipients(ctx context.Context, actorID int64, recipients []int64) ([]int64, error) {
	rows, err := s.db.Query(ctx, `SELECT ids.id FROM unnest($1::bigint[]) WITH ORDINALITY AS ids(id, position)
        WHERE NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
          (b.blocker_id=$2 AND b.blocked_id=ids.id) OR
          (b.blocked_id=$2 AND b.blocker_id=ids.id)) ORDER BY ids.position`, recipients, actorID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	result := make([]int64, 0, len(recipients))
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		result = append(result, id)
	}
	return result, rows.Err()
}

// Direct conversations cannot accept new messages or other mutations while
// either participant blocks the other. Historical chat text remains readable;
// media downloads and group-message policy have separate authorization.
func (s *server) blockedDirectConversation(ctx context.Context, conversationID, userID int64) (bool, error) {
	var blocked bool
	err := s.db.QueryRow(ctx, `
		SELECT EXISTS(
			SELECT 1 FROM conversations c
			JOIN conversation_members member ON member.conversation_id=c.id
			JOIN user_blocks b ON
				(b.blocker_id=$2 AND b.blocked_id=member.user_id)
				OR (b.blocked_id=$2 AND b.blocker_id=member.user_id)
			WHERE c.id=$1 AND c.type='direct' AND member.user_id<>$2
		)
	`, conversationID, userID).Scan(&blocked)
	return blocked, err
}

func (s *server) allowDirectConversation(w http.ResponseWriter, r *http.Request, conversationID, userID int64) bool {
	blocked, err := s.blockedDirectConversation(r.Context(), conversationID, userID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify conversation policy")
		return false
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "direct contact is blocked")
		return false
	}
	return true
}

func (s *server) blockUser(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	targetID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if targetID == claims.UserID {
		httpx.Error(w, http.StatusBadRequest, "cannot block yourself")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	defer tx.Rollback(r.Context())
	if err = lockFollowPair(r.Context(), tx, claims.UserID, targetID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	var id int64
	err = tx.QueryRow(r.Context(), `
		INSERT INTO user_blocks(blocker_id,blocked_id)
		SELECT $1,id FROM users WHERE id=$2
		ON CONFLICT(blocker_id,blocked_id) DO UPDATE SET blocker_id=EXCLUDED.blocker_id
		RETURNING blocked_id`, claims.UserID, targetID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	// A block ends the friendship and cancels any pending request between the
	// two (Master's decision, 26/12/2026). An unblock does not restore it.
	// The old direct chat stays readable (D-01).
	low, high := orderedUserPair(claims.UserID, targetID)
	if _, err = tx.Exec(r.Context(), "DELETE FROM user_follows WHERE (follower_id=$1 AND followed_id=$2) OR (follower_id=$2 AND followed_id=$1)", claims.UserID, targetID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	if _, err = tx.Exec(r.Context(), "UPDATE user_follow_notifications SET dismissed_at=COALESCE(dismissed_at,NOW()) WHERE (user_id=$1 AND actor_id=$2) OR (user_id=$2 AND actor_id=$1)", claims.UserID, targetID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	if _, err = tx.Exec(r.Context(), "DELETE FROM friend_connections WHERE user_low=$1 AND user_high=$2", low, high); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	if _, err = tx.Exec(r.Context(), `
		INSERT INTO call_revocations(reason,actor_user_id,target_user_id)
		VALUES('block',$1,$2)`, claims.UserID, targetID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot block user")
		return
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID, targetID}, realtimeEvent{Type: "friend.updated"})
	s.publishConversationEvent(r.Context(), []int64{claims.UserID, targetID}, realtimeEvent{Type: "privacy.updated"})
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true, "userId": id, "blocked": true})
}

func (s *server) unblockUser(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	targetID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if targetID == claims.UserID {
		httpx.Error(w, http.StatusBadRequest, "cannot unblock yourself")
		return
	}
	_, err := s.db.Exec(r.Context(), `
		DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, claims.UserID, targetID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot unblock user")
		return
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID, targetID}, realtimeEvent{Type: "privacy.updated"})
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true, "userId": targetID, "blocked": false})
}

func (s *server) listBlockedUsers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "no-store")
	params := r.URL.Query()
	q := strings.TrimSpace(params.Get("q"))
	if !utf8.ValidString(q) || utf8.RuneCountInString(q) > 120 || strings.ContainsRune(q, 0) {
		httpx.Error(w, 400, "invalid blocked user search")
		return
	}
	limit := 500
	if params.Has("limit") {
		v, e := strconv.Atoi(params.Get("limit"))
		if e != nil || v < 1 || v > 500 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = v
	}
	var before *time.Time
	var beforeID int64
	if params.Has("before") != params.Has("beforeId") {
		httpx.Error(w, 400, "cursor requires before and beforeId")
		return
	}
	if params.Has("before") {
		v, e := time.Parse(time.RFC3339Nano, params.Get("before"))
		id, idErr := strconv.ParseInt(params.Get("beforeId"), 10, 64)
		if e != nil || v.IsZero() || idErr != nil || id < 1 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = &v
		beforeID = id
	}
	base := ` FROM user_blocks b JOIN users u ON u.id=b.blocked_id
	 WHERE b.blocker_id=$1 AND ($2='' OR strpos(` + searchx.FoldSQL("u.username") + `,` + searchx.FoldSQL("$2") + `)>0 OR strpos(` + searchx.FoldSQL("u.display_name") + `,` + searchx.FoldSQL("$2") + `)>0)`
	rows, err := s.db.Query(r.Context(), "SELECT u.id,u.username,u.display_name,b.created_at "+base+`
	 AND ($3::timestamptz IS NULL OR (b.created_at,u.id)<($3::timestamptz,$4::bigint))
	 ORDER BY b.created_at DESC,u.id DESC LIMIT $5`, claims.UserID, q, before, beforeID, limit+1)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot list blocked users")
		return
	}
	defer rows.Close()
	type blockedUser struct {
		ID          int64     `json:"id"`
		Username    string    `json:"username"`
		DisplayName string    `json:"displayName"`
		BlockedAt   time.Time `json:"blockedAt"`
	}
	items := []blockedUser{}
	for rows.Next() {
		var item blockedUser
		if err = rows.Scan(&item.ID, &item.Username, &item.DisplayName, &item.BlockedAt); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot list blocked users")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot list blocked users")
		return
	}
	rows.Close()
	var total int64
	if err = s.db.QueryRow(r.Context(), "SELECT count(*) "+base, claims.UserID, q).Scan(&total); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot list blocked users")
		return
	}
	// Keep the legacy array, with additive date and paging response headers.
	w.Header().Add("Access-Control-Expose-Headers", "X-Total-Count, X-Next-Before, X-Next-Before-Id")
	w.Header().Set("X-Total-Count", strconv.FormatInt(total, 10))
	if len(items) > limit {
		items = items[:limit]
		last := items[len(items)-1]
		w.Header().Set("X-Next-Before", last.BlockedAt.UTC().Format(time.RFC3339Nano))
		w.Header().Set("X-Next-Before-Id", strconv.FormatInt(last.ID, 10))
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) reportUser(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	targetID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if targetID == claims.UserID {
		httpx.Error(w, http.StatusBadRequest, "cannot report yourself")
		return
	}
	var body struct {
		Reason  string `json:"reason"`
		Details string `json:"details"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid report")
		return
	}
	body.Details = strings.TrimSpace(body.Details)
	if body.Reason != "spam" && body.Reason != "harassment" && body.Reason != "impersonation" && body.Reason != "other" ||
		utf8.RuneCountInString(body.Details) > 1000 {
		httpx.Error(w, http.StatusBadRequest, "invalid report reason or details")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot report user")
		return
	}
	defer tx.Rollback(r.Context())
	// Serialize per-reporter so simultaneous reports cannot exceed the quota.
	if _, err = tx.Exec(r.Context(), "SELECT pg_advisory_xact_lock($1::bigint)", claims.UserID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot report user")
		return
	}
	var exists bool
	err = tx.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM users WHERE id=$1)", targetID).Scan(&exists)
	if err != nil || !exists {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	var count int
	err = tx.QueryRow(r.Context(), `
		SELECT COUNT(*) FROM user_reports
		WHERE reporter_id=$1 AND created_at>NOW()-INTERVAL '24 hours'
	`, claims.UserID).Scan(&count)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot report user")
		return
	}
	if count >= maxDailyUserReports {
		httpx.Error(w, http.StatusTooManyRequests, "daily report limit reached")
		return
	}
	_, err = tx.Exec(r.Context(), `
		INSERT INTO user_reports(reporter_id,reported_id,reason,details)
		VALUES($1,$2,$3,$4)`, claims.UserID, targetID, body.Reason, body.Details)
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot report user")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusCreated, map[string]any{"ok": true})
}
