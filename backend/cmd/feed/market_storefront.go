package main

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"unicode/utf8"

	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const marketSellerAccess = `NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=$1) OR (b.blocker_id=$1 AND b.blocked_id=$2))`
const marketReviewerAccess = `NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=o.buyer_id) OR (b.blocker_id=o.buyer_id AND b.blocked_id=$2))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=o.seller_id AND b.blocked_id=o.buyer_id) OR (b.blocker_id=o.buyer_id AND b.blocked_id=o.seller_id))`

func marketStoreError(w http.ResponseWriter, e error) {
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 404, "seller or order not found")
		return
	}
	httpx.Error(w, 503, "marketplace unavailable")
}
func marketSellerVisible(ctx context.Context, tx pgx.Tx, seller, viewer int64) error {
	var id int64
	return tx.QueryRow(ctx, "SELECT id FROM users WHERE id=$1 AND "+marketSellerAccess, seller, viewer).Scan(&id)
}
func (s *server) marketStorefront(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid seller")
		return
	}
	var v struct {
		ID            int64    `json:"id"`
		Username      string   `json:"username"`
		DisplayName   string   `json:"displayName"`
		Introduction  string   `json:"introduction"`
		ActiveCount   int64    `json:"activeCount"`
		SoldCount     int64    `json:"soldCount"`
		AverageRating *float64 `json:"averageRating,omitempty"`
		ReviewCount   int64    `json:"reviewCount"`
	}
	// Reviewer visibility depends only on seller and viewer. Build their
	// reciprocal block set once and calculate both rating aggregates together.
	e := s.db.QueryRow(r.Context(), `WITH blocked_reviewers AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id IN ($1,$2)
 UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id IN ($1,$2)
 )
 SELECT u.id,u.username,u.display_name,u.market_introduction,
 (SELECT count(*) FROM market_products p WHERE p.seller_id=u.id AND p.status='published' AND p.moderation_removed_at IS NULL),
 (SELECT COALESCE(sum(i.quantity),0) FROM market_orders o JOIN market_order_items i ON i.order_id=o.id WHERE o.seller_id BETWEEN u.id AND u.id AND o.status='received'),
 reviews.average_rating,reviews.review_count
 FROM users u
 CROSS JOIN LATERAL (
 SELECT avg(v.rating)::double precision AS average_rating,count(*) AS review_count
 FROM market_order_reviews v JOIN market_orders o ON o.id=v.order_id
 WHERE o.seller_id BETWEEN u.id AND u.id AND o.status='received' AND NOT EXISTS(SELECT 1 FROM blocked_reviewers b WHERE b.id=o.buyer_id)
 ) reviews
 WHERE u.id=$1 AND `+marketSellerAccess, id, marketUser(r)).Scan(&v.ID, &v.Username, &v.DisplayName, &v.Introduction, &v.ActiveCount, &v.SoldCount, &v.AverageRating, &v.ReviewCount)
	if e != nil {
		marketStoreError(w, e)
		return
	}
	httpx.JSON(w, 200, v)
}
func (s *server) marketStoreIntroduction(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	var b struct {
		Introduction string `json:"introduction"`
	}
	if !marketBody(w, r, &b) {
		return
	}
	b.Introduction = strings.TrimSpace(b.Introduction)
	if !utf8.ValidString(b.Introduction) || utf8.RuneCountInString(b.Introduction) > 1000 || strings.ContainsRune(b.Introduction, 0) {
		httpx.Error(w, 400, "invalid introduction")
		return
	}
	if _, e := s.db.Exec(r.Context(), "UPDATE users SET market_introduction=$2 WHERE id=$1", marketUser(r), b.Introduction); e != nil {
		marketStoreError(w, e)
		return
	}
	httpx.JSON(w, 200, b)
}

type marketReview struct {
	OrderID          int64  `json:"orderId"`
	ReviewerID       int64  `json:"reviewerId"`
	ReviewerUsername string `json:"reviewerUsername"`
	ReviewerName     string `json:"reviewerName"`
	Rating           int    `json:"rating"`
	Comment          string `json:"comment"`
	CreatedAt        string `json:"createdAt"`
	UpdatedAt        string `json:"updatedAt"`
}

func (s *server) marketStoreProducts(w http.ResponseWriter, r *http.Request) {
	s.marketStorePage(w, r, false)
}
func (s *server) marketStoreReviews(w http.ResponseWriter, r *http.Request) {
	s.marketStorePage(w, r, true)
}
func (s *server) marketStorePage(w http.ResponseWriter, r *http.Request, reviews bool) {
	w.Header().Set("Cache-Control", "private, no-store")
	seller, idOK := marketID(r)
	before, limit, pageOK := marketPage(r)
	if !idOK || !pageOK {
		httpx.Error(w, 400, "invalid seller or pagination")
		return
	}
	ctx := r.Context()
	viewer := marketUser(r)
	if reviews {
		// The authorization check and page use one snapshot. An authorized
		// empty page has one sentinel row; a missing/blocked seller has none.
		rows, e := s.db.Query(ctx, `WITH allowed AS MATERIALIZED (
 SELECT id FROM users WHERE id=$1 AND `+marketSellerAccess+`
 ), blocked_reviewers AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id IN ($1,$2)
 UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id IN ($1,$2)
 ), page AS MATERIALIZED (
 SELECT o.id,o.buyer_id FROM market_orders o
 WHERE o.seller_id BETWEEN $1 AND $1 AND o.status='received' AND o.id<$3
 AND EXISTS(SELECT 1 FROM allowed)
 AND o.buyer_id NOT IN(SELECT id FROM blocked_reviewers)
 AND EXISTS(SELECT 1 FROM market_order_reviews v WHERE v.order_id=o.id)
 ORDER BY o.seller_id,o.id DESC LIMIT $4
 )
 SELECT o.id IS NOT NULL,COALESCE(v.order_id,0),COALESCE(o.buyer_id,0),COALESCE(u.username,''),COALESCE(u.display_name,''),
 COALESCE(v.rating,0),COALESCE(v.comment,''),COALESCE(v.created_at::text,''),COALESCE(v.updated_at::text,'')
 FROM allowed a LEFT JOIN page o ON TRUE LEFT JOIN market_order_reviews v ON v.order_id=o.id
 LEFT JOIN users u ON u.id=o.buyer_id ORDER BY o.id DESC`, seller, viewer, before, limit+1)
		if e != nil {
			marketStoreError(w, e)
			return
		}
		items := []marketReview{}
		authorized := false
		var v marketReview
		var present bool
		for rows.Next() {
			if e = rows.Scan(&present, &v.OrderID, &v.ReviewerID, &v.ReviewerUsername, &v.ReviewerName, &v.Rating, &v.Comment, &v.CreatedAt, &v.UpdatedAt); e != nil {
				rows.Close()
				marketStoreError(w, e)
				return
			}
			authorized = true
			if present {
				items = append(items, v)
			}
		}
		e = rows.Err()
		rows.Close()
		if e != nil {
			marketStoreError(w, e)
			return
		}
		if !authorized {
			marketStoreError(w, pgx.ErrNoRows)
			return
		}
		var next *int64
		if len(items) > limit {
			items = items[:limit]
			next = &items[len(items)-1].OrderID
		}
		httpx.JSON(w, 200, map[string]any{"reviews": items, "nextBefore": next})
		return
	}
	// Select the seller and its visible products in the same snapshot.
	// Only an authorized seller with no products emits the sentinel.
	rows, e := s.db.Query(ctx, `WITH allowed AS MATERIALIZED (
 SELECT id,username,display_name,avatar_ref FROM users WHERE id=$1 AND `+marketSellerAccess+`
 ), page AS MATERIALIZED (
 SELECT p.* FROM market_products p WHERE p.seller_id BETWEEN $1 AND $1 AND p.status='published'
 AND p.moderation_removed_at IS NULL AND p.id<$3 AND EXISTS(SELECT 1 FROM allowed)
 ORDER BY p.seller_id,p.id DESC LIMIT $4
 )
 SELECT `+marketProductColumns+`,TRUE FROM page p JOIN allowed u ON u.id=p.seller_id
 UNION ALL
 SELECT 0::bigint,0::bigint,'','',0::bigint,'',0::integer,'','','','','','[]'::jsonb,'','','',FALSE,FALSE
 FROM allowed WHERE NOT EXISTS(SELECT 1 FROM page)
 ORDER BY 1 DESC`, seller, viewer, before, limit+1)
	if e != nil {
		marketStoreError(w, e)
		return
	}
	items := []marketProduct{}
	authorized := false
	var present bool
	for rows.Next() {
		v, e := scanMarketProduct(rows, &present)
		if e != nil {
			rows.Close()
			marketStoreError(w, e)
			return
		}
		authorized = true
		if present {
			s.marketProductMedia(&v, false)
			items = append(items, v)
		}
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		marketStoreError(w, e)
		return
	}
	if !authorized {
		marketStoreError(w, pgx.ErrNoRows)
		return
	}
	var next *int64
	if len(items) > limit {
		items = items[:limit]
		next = &items[len(items)-1].ID
	}
	httpx.JSON(w, 200, map[string]any{"products": items, "nextBefore": next})
}

func (s *server) marketWriteReview(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid order")
		return
	}
	var b struct {
		Rating  int    `json:"rating"`
		Comment string `json:"comment"`
	}
	if !marketBody(w, r, &b) {
		return
	}
	b.Comment = strings.TrimSpace(b.Comment)
	if b.Rating < 1 || b.Rating > 5 || !utf8.ValidString(b.Comment) || utf8.RuneCountInString(b.Comment) > 1000 || strings.ContainsRune(b.Comment, 0) {
		httpx.Error(w, 400, "invalid review")
		return
	}
	ctx := r.Context()
	buyer := marketUser(r)
	tx, e := s.db.Begin(ctx)
	if e != nil {
		marketStoreError(w, e)
		return
	}
	defer tx.Rollback(ctx)
	var seller int64
	var status string
	e = tx.QueryRow(ctx, "SELECT seller_id,status FROM market_orders WHERE id=$1 AND buyer_id=$2 FOR UPDATE", id, buyer).Scan(&seller, &status)
	if e != nil {
		marketStoreError(w, e)
		return
	}
	if seller == buyer {
		httpx.Error(w, 400, "cannot review yourself")
		return
	}
	if e = marketSellerVisible(ctx, tx, seller, buyer); e != nil {
		marketStoreError(w, e)
		return
	}
	if status != marketOrderReceived {
		httpx.Error(w, 409, "order not received")
		return
	}
	var v marketReview
	v.OrderID = id
	v.ReviewerID = buyer
	var row pgx.Row
	if r.Method == http.MethodPost {
		row = tx.QueryRow(ctx, `INSERT INTO market_order_reviews(order_id,rating,comment) VALUES($1,$2,$3)
 ON CONFLICT(order_id) DO NOTHING RETURNING rating,comment,created_at::text,updated_at::text`, id, b.Rating, b.Comment)
	} else {
		row = tx.QueryRow(ctx, `UPDATE market_order_reviews SET rating=$2,comment=$3,updated_at=NOW() WHERE order_id=$1 AND created_at>NOW()-INTERVAL '7 days'
 RETURNING rating,comment,created_at::text,updated_at::text`, id, b.Rating, b.Comment)
	}
	e = row.Scan(&v.Rating, &v.Comment, &v.CreatedAt, &v.UpdatedAt)
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 409, "review exists or edit window unavailable")
		return
	}
	if e != nil {
		marketStoreError(w, e)
		return
	}
	if e = tx.QueryRow(ctx, "SELECT username,display_name FROM users WHERE id=$1", buyer).Scan(&v.ReviewerUsername, &v.ReviewerName); e != nil {
		marketStoreError(w, e)
		return
	}
	if e = tx.Commit(ctx); e != nil {
		marketStoreError(w, e)
		return
	}
	code := 200
	if r.Method == http.MethodPost {
		code = 201
	}
	httpx.JSON(w, code, v)
}
func (s *server) marketReorder(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid order")
		return
	}
	ctx := r.Context()
	buyer := marketUser(r)
	tx, e := s.db.Begin(ctx)
	if e != nil {
		marketStoreError(w, e)
		return
	}
	defer tx.Rollback(ctx)
	var seller int64
	if e = tx.QueryRow(ctx, "SELECT seller_id FROM market_orders WHERE id=$1 AND buyer_id=$2", id, buyer).Scan(&seller); e != nil {
		marketStoreError(w, e)
		return
	}
	if seller == buyer {
		httpx.Error(w, 400, "cannot purchase own item")
		return
	}
	if e = marketSellerVisible(ctx, tx, seller, buyer); e != nil {
		marketStoreError(w, e)
		return
	}
	// Look up the ordered products by primary key even with stale seller statistics.
	rows, e := tx.Query(ctx, `SELECT i.product_id,i.title,i.quantity,p.stock,CASE WHEN p.moderation_removed_at IS NOT NULL THEN 'archived' ELSE p.status END FROM market_order_items i JOIN market_products p ON p.id=i.product_id AND p.seller_id+0=$2
 WHERE i.order_id=$1 ORDER BY p.id FOR UPDATE OF p`, id, seller)
	if e != nil {
		marketStoreError(w, e)
		return
	}
	type line struct {
		ProductID int64  `json:"productId"`
		Title     string `json:"title"`
		Quantity  int    `json:"quantity"`
		Stock     int    `json:"-"`
		Status    string `json:"-"`
	}
	lines := []line{}
	for rows.Next() {
		var l line
		if e = rows.Scan(&l.ProductID, &l.Title, &l.Quantity, &l.Stock, &l.Status); e != nil {
			rows.Close()
			marketStoreError(w, e)
			return
		}
		lines = append(lines, l)
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		marketStoreError(w, e)
		return
	}
	ids, quantities := make([]int64, 0, len(lines)), make([]int32, 0, len(lines))
	var stock int
	for _, l := range lines {
		if l.Status == "published" && l.Quantity >= 1 && l.Quantity <= 99 && l.Stock >= l.Quantity {
			ids = append(ids, l.ProductID)
			quantities = append(quantities, int32(l.Quantity))
			stock = l.Stock
		}
	}
	accepted := make(map[int64]bool, len(ids))
	if len(ids) == 1 {
		tag, e := tx.Exec(ctx, `INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,$3)
 ON CONFLICT(buyer_id,product_id) DO UPDATE SET quantity=GREATEST(market_cart_items.quantity,EXCLUDED.quantity),updated_at=NOW()
 WHERE GREATEST(market_cart_items.quantity,EXCLUDED.quantity)<=$4`, buyer, ids[0], quantities[0], stock)
		if e != nil {
			marketStoreError(w, e)
			return
		}
		accepted[ids[0]] = tag.RowsAffected() != 0
	} else if len(ids) > 1 {
		// Product locks remain held; preserve larger cart quantities without exceeding stock.
		rows, e = tx.Query(ctx, `INSERT INTO market_cart_items(buyer_id,product_id,quantity)
 SELECT $1,x.product_id,x.quantity FROM unnest($2::bigint[],$3::integer[]) AS x(product_id,quantity) ORDER BY x.product_id
 ON CONFLICT(buyer_id,product_id) DO UPDATE SET quantity=GREATEST(market_cart_items.quantity,EXCLUDED.quantity),updated_at=NOW()
 WHERE GREATEST(market_cart_items.quantity,EXCLUDED.quantity)<=(SELECT stock FROM market_products WHERE id=EXCLUDED.product_id)
 RETURNING product_id`, buyer, ids, quantities)
		if e != nil {
			marketStoreError(w, e)
			return
		}
		for rows.Next() {
			var product int64
			if e = rows.Scan(&product); e != nil {
				rows.Close()
				marketStoreError(w, e)
				return
			}
			accepted[product] = true
		}
		e = rows.Err()
		rows.Close()
		if e != nil {
			marketStoreError(w, e)
			return
		}
	}
	added, unavailable := make([]line, 0, len(ids)), make([]line, 0, len(lines)-len(ids))
	for _, l := range lines {
		if accepted[l.ProductID] {
			added = append(added, l)
		} else {
			unavailable = append(unavailable, l)
		}
	}
	if e = tx.Commit(ctx); e != nil {
		marketStoreError(w, e)
		return
	}
	httpx.JSON(w, 200, map[string]any{"added": added, "unavailable": unavailable})
}
