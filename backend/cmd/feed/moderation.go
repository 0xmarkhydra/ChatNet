package main

import (
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

// Privileges are granted only by a database administrator via feed_moderators.
func (s *server) isFeedModerator(r *http.Request, userID int64) (bool, error) {
	var allowed bool
	err := s.db.QueryRow(r.Context(),
		"SELECT EXISTS(SELECT 1 FROM feed_moderators WHERE user_id=$1)", userID,
	).Scan(&allowed)
	return allowed, err
}

type moderationGroupSnapshot struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	AvatarSet   bool   `json:"avatarSet"`
	AvatarURL   string `json:"avatarUrl,omitempty"`
}
type moderationReport struct {
	ProductSnapshot     *moderationProductSnapshot `json:"productSnapshot,omitempty"`
	GroupSnapshot       *moderationGroupSnapshot   `json:"groupSnapshot,omitempty"`
	GroupDetails        string                     `json:"groupDetails,omitempty"`
	Encrypted           bool                       `json:"encrypted,omitempty"`
	Snapshot            *string                    `json:"snapshot,omitempty"`
	SnapshotAttachments json.RawMessage            `json:"snapshotAttachments,omitempty"`
	ID                  int64                      `json:"id"`
	TargetType          string                     `json:"targetType"`
	TargetID            int64                      `json:"targetId"`
	Reporter            string                     `json:"reporter"`
	Reason              string                     `json:"reason"`
	Preview             string                     `json:"preview"`
	Status              string                     `json:"status"`
	CreatedAt           time.Time                  `json:"createdAt"`
	ReviewedAt          *time.Time                 `json:"reviewedAt,omitempty"`
}

func (s *server) getModerationMe(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	allowed, err := s.isFeedModerator(r, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]bool{"moderator": allowed})
}

func (s *server) listModerationReports(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	allowed, err := s.isFeedModerator(r, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	if !allowed {
		httpx.Error(w, 403, "moderation permission required")
		return
	}
	status := r.URL.Query().Get("status")
	if status == "" {
		status = "pending"
	}
	if status != "pending" && status != "dismissed" && status != "removed" {
		httpx.Error(w, 400, "invalid status")
		return
	}
	limit := 30
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	var before int64
	if raw := r.URL.Query().Get("before"); raw != "" {
		n, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, 400, "invalid before cursor")
			return
		}
		before = n
	}
	rows, err := s.db.Query(r.Context(), `
        SELECT * FROM (
        SELECT fr.id,fr.target_type::text,fr.target_id,CASE WHEN fr.target_type='community' THEN 'anonymous' ELSE u.username END,fr.reason,
               COALESCE(CASE fr.target_type
                 WHEN 'travel_entry' THEN (SELECT LEFT(e.title||': '||e.body,500) FROM travel_hub_entries e WHERE e.id=fr.target_id)
                 WHEN 'travel_reply' THEN (SELECT LEFT(a.body,500) FROM travel_hub_answers a WHERE a.id=fr.target_id)
                 WHEN 'community' THEN COALESCE(CASE WHEN fr.group_snapshot IS NOT NULL THEN LEFT(CONCAT_WS(' - ',fr.group_snapshot->>'name',fr.group_snapshot->>'description'),500) END,(SELECT LEFT(CONCAT_WS(' · ',g.name,g.group_description),500) FROM conversations g WHERE g.id=fr.target_id AND g.type='group'))
                 WHEN 'post' THEN (SELECT LEFT(p.content,500) FROM posts p WHERE p.id=fr.target_id)
                 WHEN 'place_review' THEN (SELECT LEFT(v.comment,500) FROM place_reviews v WHERE v.id=fr.target_id)
                 WHEN 'comment' THEN (SELECT LEFT(c.content,500) FROM comments c WHERE c.id=fr.target_id)
                 WHEN 'story' THEN (SELECT COALESCE(st.text_content,'Story ('||st.kind||')') FROM stories st WHERE st.id=fr.target_id)
               END,'[Nội dung không còn tồn tại]'),
               fr.status,fr.created_at,fr.reviewed_at,FALSE AS encrypted,NULL::text AS snapshot,NULL::jsonb AS snapshot_attachments,fr.group_snapshot,fr.group_report_details,NULL::jsonb AS product_snapshot,NULL::bigint AS reported_seller_id
        FROM feed_reports fr JOIN users u ON u.id=fr.reporter_id
        WHERE fr.status=$1 AND ($2::bigint=0 OR fr.id<$2) AND (fr.target_type<>'community' OR group_report_reviewer_allowed(fr.target_id,fr.group_snapshot,$4))
        UNION ALL
        SELECT mr.id,'message',mr.target_id,'anonymous',mr.reason,LEFT(mr.snapshot,500),mr.status,mr.created_at,mr.reviewed_at,mr.encrypted,mr.snapshot,mr.snapshot_attachments,NULL::jsonb,''::text,NULL::jsonb,NULL::bigint
        FROM message_reports mr WHERE mr.status=$1 AND ($2::bigint=0 OR mr.id<$2) AND mr.reported_user_id IS DISTINCT FROM $4::bigint
        UNION ALL
        SELECT pr.id,'product',pr.target_id,'anonymous',pr.reason,LEFT(CONCAT_WS(' - ',pr.product_snapshot->>'title',pr.product_snapshot->>'description'),500),pr.status,pr.created_at,pr.reviewed_at,FALSE,NULL::text,NULL::jsonb,NULL::jsonb,''::text,pr.product_snapshot,pr.reported_seller_id
        FROM market_product_reports pr WHERE pr.status=$1 AND ($2::bigint=0 OR pr.id<$2) AND pr.reported_seller_id IS DISTINCT FROM $4::bigint
        ) queue ORDER BY id DESC LIMIT $3
    `, status, before, limit, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load moderation reports")
		return
	}
	defer rows.Close()
	items := []moderationReport{}
	for rows.Next() {
		var item moderationReport
		var groupSnapshot, productSnapshot []byte
		var sellerID *int64
		if err := rows.Scan(&item.ID, &item.TargetType, &item.TargetID, &item.Reporter,
			&item.Reason, &item.Preview, &item.Status, &item.CreatedAt, &item.ReviewedAt, &item.Encrypted, &item.Snapshot, &item.SnapshotAttachments, &groupSnapshot, &item.GroupDetails, &productSnapshot, &sellerID); err != nil {
			httpx.Error(w, 500, "cannot read moderation reports")
			return
		}
		if len(groupSnapshot) > 0 {
			var raw struct {
				Name        string
				Description string
				AvatarRef   string
			}
			if json.Unmarshal(groupSnapshot, &raw) != nil {
				httpx.Error(w, 500, "cannot read group snapshot")
				return
			}
			v := &moderationGroupSnapshot{Name: raw.Name, Description: raw.Description, AvatarSet: raw.AvatarRef != ""}
			if v.AvatarSet && s.storage != nil && s.storage.Configured() {
				v.AvatarURL, _ = s.storage.SignedGetURL(raw.AvatarRef, time.Hour)
			}
			item.GroupSnapshot = v
		}
		if len(productSnapshot) > 0 {
			var v moderationProductSnapshot
			if json.Unmarshal(productSnapshot, &v) != nil {
				httpx.Error(w, 500, "cannot read product snapshot")
				return
			}
			p := marketProduct{Images: v.Images}
			if sellerID != nil {
				p.SellerID = *sellerID
			}
			s.marketProductMedia(&p, true)
			v.Images = p.Images
			item.ProductSnapshot = &v
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot read moderation reports")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, items)
}

func (s *server) reviewModerationReport(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body struct {
		Decision string `json:"decision"`
		Reason   string `json:"reason,omitempty"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return
	}
	body.Decision = strings.ToLower(strings.TrimSpace(body.Decision))
	if body.Decision != "dismiss" && body.Decision != "remove" {
		httpx.Error(w, 400, "decision must be dismiss or remove")
		return
	}
	body.Reason = strings.TrimSpace(body.Reason)
	if body.Reason == "" {
		body.Reason = "Content removed for violation of community guidelines"
	}
	if !validModerationReason(body.Reason) {
		httpx.Error(w, 400, "invalid moderation reason")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	defer tx.Rollback(r.Context())

	// Holding this lock prevents revocation of review privileges mid-action.
	var moderatorID int64
	if err := tx.QueryRow(r.Context(),
		"SELECT user_id FROM feed_moderators WHERE user_id=$1 FOR SHARE", claims.UserID,
	).Scan(&moderatorID); err != nil {
		httpx.Error(w, 403, "moderation permission required")
		return
	}
	var targetType, status string
	var targetID int64
	err = tx.QueryRow(r.Context(),
		"SELECT target_type,target_id,status FROM feed_reports WHERE id=$1", id,
	).Scan(&targetType, &targetID, &status)
	if errors.Is(err, pgx.ErrNoRows) {
		if s.reviewMarketProductReport(w, r, tx, id, claims.UserID, body.Decision, body.Reason) {
			return
		}
		s.reviewChatMessageReport(w, r, tx, id, claims.UserID, body.Decision)
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load report")
		return
	}
	if _, err = tx.Exec(r.Context(), `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:feed-report-review:'||$1::text||':'||$2::bigint::text,0))`, targetType, targetID); err != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return
	}
	if err = tx.QueryRow(r.Context(), "SELECT status FROM feed_reports WHERE id=$1 FOR UPDATE", id).Scan(&status); err != nil {
		httpx.Error(w, 404, "report not found")
		return
	}
	if targetType == "community" {
		var allowed bool
		if e := tx.QueryRow(r.Context(), "SELECT group_report_reviewer_allowed(target_id,group_snapshot,$2) FROM feed_reports WHERE id=$1", id, claims.UserID).Scan(&allowed); e != nil || !allowed {
			httpx.Error(w, 404, "report not found")
			return
		}
	}
	if status != "pending" {
		httpx.Error(w, 409, "report already reviewed")
		return
	}
	var notifiedAuthor int64
	if body.Decision == "remove" {
		if targetType == "community" {
			if _, err := tx.Exec(r.Context(), "UPDATE conversations SET group_visibility='private' WHERE id=$1 AND type='group'", targetID); err != nil {
				httpx.Error(w, 500, "cannot delist group")
				return
			}
		} else if targetType == "travel_entry" || targetType == "travel_reply" {
			query := "DELETE FROM travel_hub_entries WHERE id=$1"
			if targetType == "travel_reply" {
				query = "DELETE FROM travel_hub_answers WHERE id=$1"
			}
			if _, err := tx.Exec(r.Context(), query, targetID); err != nil {
				httpx.Error(w, 500, "cannot remove reported content")
				return
			}
		} else {
			notifiedAuthor, err = hideModeratedContent(r.Context(), tx, targetType, targetID, claims.UserID, body.Reason)
			if err != nil {
				httpx.Error(w, 500, "cannot hide reported content")
				return
			}
		}
		// Resolve duplicate reports on the same target in one transaction.
		_, err = tx.Exec(r.Context(), `
            UPDATE feed_reports SET status='removed',reviewed_by=$1,reviewed_at=NOW()
            WHERE target_type=$2 AND target_id=$3 AND status='pending'
        `, claims.UserID, targetType, targetID)
	} else {
		_, err = tx.Exec(r.Context(), `
            UPDATE feed_reports SET status='dismissed',reviewed_by=$1,reviewed_at=NOW()
            WHERE id=$2 AND status='pending'
        `, claims.UserID, id)
	}
	if err != nil {
		httpx.Error(w, 500, "cannot review report")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot save moderation decision")
		return
	}
	if notifiedAuthor > 0 {
		s.publishFeedNotificationUpdate(r.Context(), []int64{notifiedAuthor})
	}
	httpx.JSON(w, 200, map[string]any{"id": id, "status": map[bool]string{true: "removed", false: "dismissed"}[body.Decision == "remove"]})
}

func (s *server) reviewChatMessageReport(w http.ResponseWriter, r *http.Request, tx pgx.Tx, id, reviewer int64, decision string) {
	ctx := r.Context()
	var target, room int64
	var sender *int64
	var encrypted bool
	var status string
	err := tx.QueryRow(ctx, `SELECT target_id,conversation_id,reported_user_id,encrypted,status
 FROM message_reports WHERE id=$1 AND reported_user_id IS DISTINCT FROM $2::bigint`, id, reviewer).Scan(&target, &room, &sender, &encrypted, &status)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "report not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load report")
		return
	}
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:message-report-review:' || $1::boolean::text || ':' || $2::bigint::text,0))`, encrypted, target); err != nil {
		httpx.Error(w, 503, "cannot load report")
		return
	}
	if err = tx.QueryRow(ctx, "SELECT status FROM message_reports WHERE id=$1 AND reported_user_id IS DISTINCT FROM $2::bigint FOR UPDATE", id, reviewer).Scan(&status); err != nil {
		httpx.Error(w, 404, "report not found")
		return
	}
	if status != "pending" {
		httpx.Error(w, 409, "report already reviewed")
		return
	}
	if encrypted && decision == "remove" {
		httpx.Error(w, 409, "encrypted content cannot be recalled from devices")
		return
	}
	if decision == "remove" {
		if sender != nil {
			var removed int64
			err = tx.QueryRow(ctx, `UPDATE messages SET text='',deleted_at=COALESCE(deleted_at,NOW()),edited_at=NULL
   WHERE id=$1 AND conversation_id=$2 AND user_id=$3 RETURNING id`, target, room, *sender).Scan(&removed)
			if err != nil && !errors.Is(err, pgx.ErrNoRows) {
				httpx.Error(w, 500, "cannot remove reported content")
				return
			}
			if err == nil {
				for _, q := range []string{"DELETE FROM message_pins WHERE message_id=$1", "DELETE FROM message_attachments WHERE message_id=$1", "DELETE FROM message_translations WHERE message_id=$1"} {
					if _, err = tx.Exec(ctx, q, removed); err != nil {
						httpx.Error(w, 500, "cannot remove reported content")
						return
					}
				}
			}
		}
		_, err = tx.Exec(ctx, `UPDATE message_reports SET status='removed',reviewed_by=$1,reviewed_at=NOW()
  WHERE target_id=$2 AND encrypted=FALSE AND status='pending'`, reviewer, target)
	} else {
		_, err = tx.Exec(ctx, "UPDATE message_reports SET status='dismissed',reviewed_by=$1,reviewed_at=NOW() WHERE id=$2 AND status='pending'", reviewer, id)
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 500, "cannot save moderation decision")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"id": id, "status": map[bool]string{true: "removed", false: "dismissed"}[decision == "remove"]})
}
