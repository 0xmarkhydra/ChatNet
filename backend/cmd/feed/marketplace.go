package main

import (
	"encoding/json"
	"errors"
	"io"
	"math"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"chatnet/cmd/feed/internal/marketplace"
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
)

var marketKey = regexp.MustCompile("^[A-Za-z0-9_-]{8,100}$")

type marketProduct struct {
	Category        string              `json:"category"`
	Condition       string              `json:"condition"`
	City            string              `json:"city"`
	District        string              `json:"district"`
	Images          []mediax.Attachment `json:"images"`
	ImageURL        string              `json:"imageUrl,omitempty"`
	SellerUsername  string              `json:"sellerUsername"`
	SellerName      string              `json:"sellerName"`
	SellerAvatarURL string              `json:"sellerAvatarUrl,omitempty"`
	CreatedAt       string              `json:"createdAt"`
	ID              int64               `json:"id"`
	SellerID        int64               `json:"sellerId"`
	Title           string              `json:"title"`
	Description     string              `json:"description"`
	PriceAmount     int64               `json:"priceAmount"`
	PriceUnit       string              `json:"priceUnit"`
	Stock           int                 `json:"stock"`
	Status          string              `json:"status"`
}
type marketCartLine struct {
	marketProduct
	Quantity int `json:"quantity"`
}
type marketOrder struct {
	BuyerID           int64  `json:"buyerId"`
	TrackingCode      string `json:"trackingCode,omitempty"`
	InventoryReserved bool   `json:"inventoryReserved"`
	ID                int64  `json:"id"`
	SellerID          int64  `json:"sellerId"`
	AmountTotal       int64  `json:"amountTotal"`
	PriceUnit         string `json:"priceUnit"`
	Status            string `json:"status"`
	CreatedAt         string `json:"createdAt"`
}

// marketSellerOrder adds what the seller needs to handle an order.
type marketSellerOrder struct {
	marketOrder
	BuyerName     string            `json:"buyerName"`
	BuyerUsername string            `json:"buyerUsername"`
	Items         []marketOrderItem `json:"items"`
}

func (s *server) mountMarketplace(mux *http.ServeMux) {
	add := func(method, path string, h http.HandlerFunc) {
		mux.Handle(method+" "+path, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
	add("GET", "/api/marketplace/products", s.marketProducts)
	add("GET", "/api/marketplace/products/mine", s.marketProductsMine)
	add("POST", "/api/marketplace/products", s.marketDraft)
	add("POST", "/api/marketplace/products/{id}/publish", s.marketPublish)
	add("GET", "/api/marketplace/cart", s.marketCart)
	add("PUT", "/api/marketplace/cart/{id}", s.marketPutCart)
	add("DELETE", "/api/marketplace/cart/{id}", s.marketDeleteCart)
	order := func(method, path string, h http.HandlerFunc) {
		mux.Handle(method+" "+path, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
	order("GET", "/api/marketplace/products/{id}", s.marketProductDetail)
	order("GET", "/api/marketplace/sellers/{id}", s.marketStorefront)
	order("GET", "/api/marketplace/sellers/{id}/products", s.marketStoreProducts)
	order("GET", "/api/marketplace/sellers/{id}/reviews", s.marketStoreReviews)
	order("PUT", "/api/marketplace/sellers/me/introduction", s.marketStoreIntroduction)
	order("POST", "/api/marketplace/orders/{id}/review", s.marketWriteReview)
	order("PATCH", "/api/marketplace/orders/{id}/review", s.marketWriteReview)
	order("POST", "/api/marketplace/orders/{id}/reorder", s.marketReorder)
	order("PATCH", "/api/marketplace/products/{id}", s.marketEditProduct)
	order("POST", "/api/marketplace/products/{id}/unpublish", s.marketUnpublish)
	order("POST", "/api/marketplace/orders", s.marketCheckout)
	order("GET", "/api/marketplace/orders", s.marketOrders)
	order("GET", "/api/marketplace/orders/seller", s.marketSellerOrders)
	order("GET", "/api/marketplace/orders/{id}", s.marketOrderDetail)
	order("PUT", "/api/marketplace/orders/{id}/status", s.marketOrderStatus)
}
func marketUser(r *http.Request) int64 {
	c, _ := authx.ClaimsFromContext(r.Context())
	return c.UserID
}
func marketBody(w http.ResponseWriter, r *http.Request, dst any) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 32*1024))
	d.DisallowUnknownFields()
	if d.Decode(dst) != nil {
		httpx.Error(w, 400, "invalid JSON")
		return false
	}
	var extra any
	if err := d.Decode(&extra); !errors.Is(err, io.EOF) {
		httpx.Error(w, 400, "invalid JSON or body too large")
		return false
	}
	return true
}
func marketID(r *http.Request) (int64, bool) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	return id, err == nil && id > 0
}
func marketPage(r *http.Request) (int64, int, bool) {
	before := int64(math.MaxInt64)
	limit := 30
	if v := r.URL.Query().Get("before"); v != "" {
		x, e := strconv.ParseInt(v, 10, 64)
		if e != nil || x <= 0 {
			return 0, 0, false
		}
		before = x
	}
	if v := r.URL.Query().Get("limit"); v != "" {
		x, e := strconv.Atoi(v)
		if e != nil || x < 1 || x > 50 {
			return 0, 0, false
		}
		limit = x
	}
	return before, limit, true
}
func (s *server) marketProducts(w http.ResponseWriter, r *http.Request) {
	s.marketListProducts(w, r, false)
}
func (s *server) marketProductsMine(w http.ResponseWriter, r *http.Request) {
	s.marketListProducts(w, r, true)
}
func (s *server) marketPublish(w http.ResponseWriter, r *http.Request) {
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	var published int64
	err := s.db.QueryRow(r.Context(), `UPDATE market_products SET status='published',updated_at=NOW()
 WHERE id=$1 AND seller_id=$2 AND moderation_removed_at IS NULL AND status IN ('draft','archived') RETURNING id`, id, marketUser(r)).Scan(&published)
	if err == pgx.ErrNoRows {
		httpx.Error(w, 404, "draft not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "unable to publish")
		return
	}
	httpx.JSON(w, 200, map[string]any{"id": published, "status": "published"})
}
func (s *server) marketCart(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	q := r.URL.Query()
	versioned := q.Get("versioned") == "1"
	paginated := versioned || q.Has("limit") || q.Has("cursor")
	limit := 200
	if q.Has("limit") {
		n, err := strconv.Atoi(q.Get("limit"))
		if err != nil || n < 1 || n > 200 {
			httpx.Error(w, 400, "invalid pagination")
			return
		}
		limit = n
	}
	var cursorTime *time.Time
	var cursorID int64
	if q.Has("cursor") {
		stamp, rawID, ok := strings.Cut(q.Get("cursor"), "/")
		at, timeErr := time.Parse(time.RFC3339Nano, stamp)
		id, idErr := strconv.ParseInt(rawID, 10, 64)
		if !ok || timeErr != nil || idErr != nil || id <= 0 || at.Year() < 1 {
			httpx.Error(w, 400, "invalid pagination")
			return
		}
		cursorTime, cursorID = &at, id
	}
	readLimit := limit
	if paginated {
		readLimit++
	}
	ctx := r.Context()
	query := s.db.Query
	var tx pgx.Tx
	var version string
	if versioned {
		var err error
		tx, err = s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
		if err != nil {
			httpx.Error(w, 503, "unable to load cart")
			return
		}
		defer tx.Rollback(ctx)
		query = tx.Query
		// The revision and page must observe the same snapshot. Include visible
		// membership, ordering, quantities and current product quote fields.
		err = tx.QueryRow(ctx, `SELECT encode(sha256(convert_to(COALESCE(string_agg(
 jsonb_build_array(c.product_id,c.quantity,extract(epoch FROM c.updated_at),p.seller_id,
 p.price_amount,p.price_unit,p.stock,p.status,extract(epoch FROM p.updated_at))::text,
 E'\n' ORDER BY c.product_id),''),'UTF8')),'hex')
 FROM market_cart_items c JOIN market_products p ON p.id=c.product_id
 WHERE c.buyer_id=$1 AND p.moderation_removed_at IS NULL
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$1 AND b.blocked_id=p.seller_id) OR (b.blocker_id=p.seller_id AND b.blocked_id=$1))`, marketUser(r)).Scan(&version)
		if err != nil {
			httpx.Error(w, 503, "unable to load cart")
			return
		}
	}
	// Page the narrow cart keys before projecting product/media data. The
	// bounded head is sufficient only when it contains a full visible page
	// or the entire unblocked cart; otherwise search the whole cart.
	rows, e := query(ctx, `WITH blocked_sellers AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id=$2
 ), head AS MATERIALIZED (
 SELECT product_id,quantity,updated_at FROM market_cart_items WHERE buyer_id=$2
 AND NOT EXISTS(SELECT 1 FROM blocked_sellers)
 AND ($3::timestamptz IS NULL OR (updated_at,product_id)<($3,$4::bigint))
 ORDER BY updated_at DESC,product_id DESC LIMIT $1*2
 ), visible_head AS MATERIALIZED (
 SELECT c.product_id,c.quantity,c.updated_at FROM head c JOIN market_products p ON p.id=c.product_id
 WHERE p.moderation_removed_at IS NULL ORDER BY c.updated_at DESC,c.product_id DESC LIMIT $1
 ), full_scan AS MATERIALIZED (
 SELECT EXISTS(SELECT 1 FROM blocked_sellers) OR ((SELECT count(*) FROM head)=$1*2 AND (SELECT count(*) FROM visible_head)<$1) AS needed
 ), page AS MATERIALIZED (
 SELECT product_id,quantity,updated_at FROM visible_head WHERE NOT (SELECT needed FROM full_scan)
 UNION ALL
 SELECT product_id,quantity,updated_at FROM (
 SELECT c.product_id,c.quantity,c.updated_at FROM market_cart_items c JOIN market_products p ON p.id=c.product_id
 WHERE (SELECT needed FROM full_scan) AND c.buyer_id=$2 AND p.moderation_removed_at IS NULL
 AND p.seller_id NOT IN(SELECT id FROM blocked_sellers)
 AND ($3::timestamptz IS NULL OR (c.updated_at,c.product_id)<($3,$4::bigint))
 ORDER BY c.updated_at DESC,c.product_id DESC LIMIT $1
 ) fallback
 )
 SELECT `+marketProductColumns+`,c.quantity,count(*) OVER (),c.updated_at FROM page c JOIN market_products p ON p.id=c.product_id
 JOIN users u ON u.id=p.seller_id ORDER BY c.updated_at DESC,c.product_id DESC`, readLimit, marketUser(r), cursorTime, cursorID)
	if e != nil {
		httpx.Error(w, 503, "unable to load cart")
		return
	}
	defer rows.Close()
	items := []marketCartLine{}
	var qty, pageSize int
	var lastTime time.Time
	var next *string
	for rows.Next() {
		var updatedAt time.Time
		p, e := scanMarketProduct(rows, &qty, &pageSize, &updatedAt)
		if e != nil {
			httpx.Error(w, 503, "unable to load cart")
			return
		}
		if len(items) == limit {
			cursor := lastTime.UTC().Format(time.RFC3339Nano) + "/" + strconv.FormatInt(items[len(items)-1].ID, 10)
			next = &cursor
			continue
		}
		if len(items) == 0 {
			items = make([]marketCartLine, 0, min(pageSize, limit))
		}
		s.marketProductMedia(&p, false)
		items = append(items, marketCartLine{marketProduct: p, Quantity: qty})
		lastTime = updatedAt
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "unable to load cart")
		return
	}
	rows.Close()
	if tx != nil {
		if e = tx.Commit(ctx); e != nil {
			httpx.Error(w, 503, "unable to load cart")
			return
		}
	}
	response := map[string]any{"items": items}
	if versioned {
		response["cartVersion"] = version
	}
	if paginated {
		response["nextCursor"] = next
	}
	httpx.JSON(w, 200, response)
}

func (s *server) marketPutCart(w http.ResponseWriter, r *http.Request) {
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	var b struct {
		Quantity int `json:"quantity"`
	}
	if !marketBody(w, r, &b) {
		return
	}
	if b.Quantity < 1 || b.Quantity > 99 {
		httpx.Error(w, 400, "invalid quantity")
		return
	}
	tag, err := s.db.Exec(r.Context(), `INSERT INTO market_cart_items(buyer_id,product_id,quantity)
 SELECT $1,p.id,$3 FROM market_products p WHERE p.id=$2 AND p.seller_id<>$1
 AND p.status='published' AND p.moderation_removed_at IS NULL AND p.stock >= $3 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=p.seller_id) OR (b.blocker_id=p.seller_id AND b.blocked_id=$1))
 ON CONFLICT(buyer_id,product_id) DO UPDATE SET quantity=EXCLUDED.quantity,updated_at=NOW()`,
		marketUser(r), id, b.Quantity)
	if err != nil {
		httpx.Error(w, 500, "unable to update cart")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 409, "product unavailable")
		return
	}
	w.WriteHeader(204)
}
func (s *server) marketDeleteCart(w http.ResponseWriter, r *http.Request) {
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	_, err := s.db.Exec(r.Context(), `DELETE FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2`, marketUser(r), id)
	if err != nil {
		httpx.Error(w, 500, "unable to update cart")
		return
	}
	w.WriteHeader(204)
}

func (s *server) marketCheckout(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	var b struct {
		SellerID       int64   `json:"sellerId"`
		IdempotencyKey string  `json:"idempotencyKey"`
		CartSignature  *string `json:"cartSignature"`
	}
	if !marketBody(w, r, &b) {
		return
	}
	buyer := marketUser(r)
	if b.SellerID <= 0 || b.SellerID == buyer || !marketKey.MatchString(b.IdempotencyKey) {
		httpx.Error(w, 400, "invalid checkout")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	defer tx.Rollback(ctx)
	// Serialize duplicate keys before touching the stock, including retries
	// whose original order has since been confirmed or cancelled.
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:market-checkout:' || $1::bigint::text || ':' || $2,0))`, buyer, b.IdempotencyKey); err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	var existing, seller int64
	var total int64
	var status, unit string
	var reserved bool
	err = tx.QueryRow(ctx, `SELECT id,seller_id,amount_total,price_unit,status,inventory_reserved FROM market_orders WHERE buyer_id=$1 AND idempotency_key=$2`, buyer, b.IdempotencyKey).Scan(&existing, &seller, &total, &unit, &status, &reserved)
	if err == nil {
		if seller != b.SellerID {
			httpx.Error(w, 409, "checkout key already used")
			return
		}
		if tx.Commit(ctx) != nil {
			httpx.Error(w, 503, "checkout unavailable")
			return
		}
		httpx.JSON(w, 200, map[string]any{"id": existing, "amountTotal": total, "priceUnit": unit, "status": status, "inventoryReserved": reserved, "notice": "No money collected in app."})
		return
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	// Different request keys must not consume the same seller cart snapshot.
	// Acquire the pair lock before quoting, after resolving an existing receipt.
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:market-cart-checkout:' || $1::bigint::text || ':' || $2::bigint::text,0))`, buyer, b.SellerID); err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	rows, err := tx.Query(ctx, `SELECT p.id,p.title,p.price_amount,p.price_unit,p.stock,c.quantity,c.updated_at
 FROM market_cart_items c JOIN market_products p ON p.id=c.product_id
 WHERE c.buyer_id=$1 AND p.seller_id=$2 AND p.status='published' AND p.moderation_removed_at IS NULL AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=p.seller_id) OR (b.blocker_id=p.seller_id AND b.blocked_id=$1))
 ORDER BY p.id FOR UPDATE OF p`, buyer, b.SellerID)
	if err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	lines := []marketplace.QuoteLine{}
	var productIDs []int64
	var cartUpdatedAt []time.Time
	for rows.Next() {
		var l marketplace.QuoteLine
		var updatedAt time.Time
		if err = rows.Scan(&l.ID, &l.Title, &l.Price, &l.Unit, &l.Stock, &l.Quantity, &updatedAt); err != nil {
			rows.Close()
			httpx.Error(w, 503, "checkout unavailable")
			return
		}
		lines = append(lines, l)
		productIDs = append(productIDs, l.ID)
		cartUpdatedAt = append(cartUpdatedAt, updatedAt)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	// A resumed request must never order a different cart if the first request
	// did not reach the server. Existing orders were resolved above.
	if b.CartSignature != nil {
		parts := make([]string, 0, len(lines))
		for _, line := range lines {
			parts = append(parts, strconv.FormatInt(line.ID, 10)+":"+strconv.Itoa(line.Quantity))
		}
		if strings.Join(parts, "|") != *b.CartSignature {
			httpx.Error(w, 409, "cart changed")
			return
		}
	}
	total, unit, err = marketplace.Quote(lines)
	if err != nil {
		httpx.Error(w, 409, "invalid cart or price unit mismatch")
		return
	}
	var id int64
	err = tx.QueryRow(ctx, `INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved)
 VALUES($1,$2,$3,$4,$5,$6,true) RETURNING id`, buyer, b.SellerID, b.IdempotencyKey, total, unit, marketOrderPending).Scan(&id)
	if err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	// The quote already locks every product in ascending ID order. Apply
	// the same validated quantities and prices without per-line round trips.
	if len(lines) == 1 {
		l := lines[0]
		tag, err := tx.Exec(ctx, "UPDATE market_products SET stock=stock-$2,updated_at=NOW() WHERE id=$1 AND stock >= $2", l.ID, l.Quantity)
		if err != nil {
			httpx.Error(w, 503, "checkout unavailable")
			return
		}
		if tag.RowsAffected() != 1 {
			httpx.Error(w, 409, "product unavailable")
			return
		}
		if _, err = tx.Exec(ctx, `INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,$3,$4,$5)`, id, l.ID, l.Title, l.Price, l.Quantity); err != nil {
			httpx.Error(w, 503, "checkout unavailable")
			return
		}
	} else {
		titles := make([]string, len(lines))
		prices := make([]int64, len(lines))
		quantities := make([]int32, len(lines))
		for i, l := range lines {
			titles[i], prices[i], quantities[i] = l.Title, l.Price, int32(l.Quantity)
		}
		var reservedCount, itemCount int64
		err = tx.QueryRow(ctx, `WITH cart AS MATERIALIZED (
 SELECT x.id,x.title,x.price,x.quantity FROM unnest($2::bigint[],$3::text[],$4::bigint[],$5::integer[]) AS x(id,title,price,quantity)
 ), reserved AS (
 UPDATE market_products p SET stock=p.stock-x.quantity,updated_at=NOW() FROM cart x
 WHERE p.id=x.id AND p.stock>=x.quantity RETURNING p.id
 ), items AS (
 INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity)
 SELECT $1,x.id,x.title,x.price,x.quantity FROM cart x JOIN reserved r ON r.id=x.id
 WHERE (SELECT count(*) FROM reserved)=(SELECT count(*) FROM cart) RETURNING 1
 )
 SELECT (SELECT count(*) FROM reserved),(SELECT count(*) FROM items)`, id, productIDs, titles, prices, quantities).Scan(&reservedCount, &itemCount)
		if err != nil {
			httpx.Error(w, 503, "checkout unavailable")
			return
		}
		if reservedCount != int64(len(lines)) {
			httpx.Error(w, 409, "product unavailable")
			return
		}
		if itemCount != int64(len(lines)) {
			httpx.Error(w, 503, "checkout unavailable")
			return
		}
	}
	// Remove only the exact cart snapshot ordered by this transaction. A line
	// changed since the quote or belonging to another seller stays in the cart.
	if _, err = tx.Exec(ctx, `DELETE FROM market_cart_items c USING market_order_items i,
 unnest($3::bigint[],$4::timestamptz[]) AS snapshot(product_id,updated_at)
 WHERE i.order_id=$1 AND c.buyer_id=$2 AND c.product_id=i.product_id AND c.quantity=i.quantity
 AND snapshot.product_id=c.product_id AND snapshot.updated_at=c.updated_at`, id, buyer, productIDs, cartUpdatedAt); err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	if _, err = tx.Exec(ctx, "INSERT INTO market_order_history(order_id,status,actor_role) VALUES($1,$2,'buyer')", id, marketOrderPending); err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	notice, err := insertMarketOrderNotice(ctx, tx, id, "seller", "buyer", marketOrderPending)
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		httpx.Error(w, 503, "checkout unavailable")
		return
	}
	s.publishMarketOrderNotices(ctx, []int64{notice})
	httpx.JSON(w, 201, map[string]any{"id": id, "amountTotal": total, "priceUnit": unit, "status": marketOrderPending, "inventoryReserved": true, "notice": "No money collected in app. Inventory reserved; confirm with the seller."})
}

func (s *server) marketOrders(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	before, limit, ok := marketPage(r)
	if !ok {
		httpx.Error(w, 400, "invalid pagination")
		return
	}
	// Keep the role key in the ordering and express the equality as a
	// single-key range so generic plans can use the matching composite index.
	const columns = `SELECT id,buyer_id,seller_id,amount_total,price_unit,status,created_at::text,tracking_code,inventory_reserved FROM market_orders WHERE `
	query := columns + `buyer_id BETWEEN $1 AND $1 AND id<$2 ORDER BY buyer_id,id DESC LIMIT $3`
	rows, err := s.db.Query(r.Context(), query, marketUser(r), before, limit)
	if err != nil {
		httpx.Error(w, 503, "unable to load orders")
		return
	}
	defer rows.Close()
	orders := []marketOrder{}
	for rows.Next() {
		var o marketOrder
		if err = rows.Scan(&o.ID, &o.BuyerID, &o.SellerID, &o.AmountTotal, &o.PriceUnit, &o.Status, &o.CreatedAt, &o.TrackingCode, &o.InventoryReserved); err != nil {
			httpx.Error(w, 503, "unable to load orders")
			return
		}
		orders = append(orders, o)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "unable to load orders")
		return
	}
	httpx.JSON(w, 200, map[string]any{"orders": orders})
}

// marketSellerOrders lists the viewer's own sales; ?status= keeps one state.
func (s *server) marketSellerOrders(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	before, limit, ok := marketPage(r)
	status := r.URL.Query().Get("status")
	if !ok || (status != "" && status != marketOrderPending && !validOrderAction(status)) {
		httpx.Error(w, 400, "invalid pagination or status")
		return
	}
	rows, err := s.db.Query(r.Context(), `SELECT o.id,o.buyer_id,o.seller_id,o.amount_total,o.price_unit,o.status,o.created_at::text,o.tracking_code,o.inventory_reserved,
 u.display_name,u.username,
 (SELECT COALESCE(jsonb_agg(jsonb_build_object('productId',i.product_id,'title',i.title,'unitPrice',i.unit_price,'quantity',i.quantity) ORDER BY i.product_id),'[]') FROM market_order_items i WHERE i.order_id=o.id)
 FROM market_orders o JOIN users u ON u.id=o.buyer_id
 WHERE o.seller_id BETWEEN $1 AND $1 AND o.id<$2 AND ($4='' OR o.status=$4) ORDER BY o.seller_id,o.id DESC LIMIT $3`, marketUser(r), before, limit, status)
	if err != nil {
		httpx.Error(w, 503, "unable to load orders")
		return
	}
	defer rows.Close()
	orders := []marketSellerOrder{}
	for rows.Next() {
		var o marketSellerOrder
		if err = rows.Scan(&o.ID, &o.BuyerID, &o.SellerID, &o.AmountTotal, &o.PriceUnit, &o.Status, &o.CreatedAt, &o.TrackingCode, &o.InventoryReserved, &o.BuyerName, &o.BuyerUsername, &o.Items); err != nil {
			httpx.Error(w, 503, "unable to load orders")
			return
		}
		orders = append(orders, o)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "unable to load orders")
		return
	}
	httpx.JSON(w, 200, map[string]any{"orders": orders})
}
