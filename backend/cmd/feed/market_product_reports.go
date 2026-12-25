package main

import (
	"errors"
	"net/http"

	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
)

type moderationProductSnapshot struct {
	Title       string              `json:"title"`
	Description string              `json:"description"`
	PriceAmount int64               `json:"priceAmount"`
	PriceUnit   string              `json:"priceUnit"`
	Images      []mediax.Attachment `json:"images"`
}

func (s *server) reportMarketProduct(w http.ResponseWriter, r *http.Request, reporter, product int64, reason string) {
	ctx := r.Context()
	// Lock the visible product while taking its snapshot. Conflict does not
	// replace evidence, reopen a reviewed report or reveal other reporters.
	tag, err := s.db.Exec(ctx, `INSERT INTO market_product_reports(reporter_id,reported_seller_id,target_id,reason,product_snapshot)
 SELECT $1,p.seller_id,p.id,$3,jsonb_build_object('title',p.title,'description',p.description,
 'priceAmount',p.price_amount,'priceUnit',p.price_unit,'images',p.images)
 FROM market_products p WHERE p.id=$2 AND p.seller_id<>$1 AND p.status='published' AND p.moderation_removed_at IS NULL
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=p.seller_id) OR (b.blocker_id=p.seller_id AND b.blocked_id=$1))
 FOR SHARE OF p ON CONFLICT(reporter_id,target_id) DO NOTHING`, reporter, product, reason)
	if err != nil {
		httpx.Error(w, 503, "cannot report product")
		return
	}
	if tag.RowsAffected() == 0 {
		var duplicate bool
		if err = s.db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM market_product_reports WHERE reporter_id=$1 AND target_id=$2)", reporter, product).Scan(&duplicate); err != nil {
			httpx.Error(w, 503, "cannot report product")
			return
		}
		if !duplicate {
			httpx.Error(w, 404, "content not found")
			return
		}
	}
	httpx.JSON(w, 201, map[string]string{"status": "received"})
}

// A separate table shares the existing moderation queue ID sequence. The
// caller has already locked the reviewer's moderator privilege.
func (s *server) reviewMarketProductReport(w http.ResponseWriter, r *http.Request, tx pgx.Tx, id, reviewer int64, decision, reason string) bool {
	ctx := r.Context()
	var target int64
	var status string
	err := tx.QueryRow(ctx, "SELECT target_id,status FROM market_product_reports WHERE id=$1 AND reported_seller_id IS DISTINCT FROM $2", id, reviewer).Scan(&target, &status)
	if errors.Is(err, pgx.ErrNoRows) {
		return false
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load report")
		return true
	}
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:feed-report-review:product:'||$1::bigint::text,0))`, target); err != nil {
		httpx.Error(w, 503, "moderation unavailable")
		return true
	}
	if err = tx.QueryRow(ctx, "SELECT status FROM market_product_reports WHERE id=$1 AND reported_seller_id IS DISTINCT FROM $2 FOR UPDATE", id, reviewer).Scan(&status); err != nil {
		httpx.Error(w, 404, "report not found")
		return true
	}
	if status != "pending" {
		httpx.Error(w, 409, "report already reviewed")
		return true
	}
	var author int64
	if decision == "remove" {
		author, err = hideModeratedContent(ctx, tx, "product", target, reviewer, reason)
		if err == nil {
			_, err = tx.Exec(ctx, "UPDATE market_product_reports SET status='removed',reviewed_by=$1,reviewed_at=NOW() WHERE target_id=$2 AND status='pending'", reviewer, target)
		}
	} else {
		_, err = tx.Exec(ctx, "UPDATE market_product_reports SET status='dismissed',reviewed_by=$1,reviewed_at=NOW() WHERE id=$2 AND status='pending'", reviewer, id)
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 500, "cannot save moderation decision")
		return true
	}
	if author > 0 {
		s.publishFeedNotificationUpdate(ctx, []int64{author})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"id": id, "status": map[bool]string{true: "removed", false: "dismissed"}[decision == "remove"]})
	return true
}
