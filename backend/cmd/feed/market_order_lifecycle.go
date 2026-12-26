package main

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const (
	marketOrderPending   = "pending_confirmation"
	marketOrderConfirmed = "confirmed"
	marketOrderShipping  = "shipping"
	marketOrderReceived  = "received"
	marketOrderCancelled = "cancelled"
)

type marketOrderItem struct {
	ProductID int64  `json:"productId"`
	Title     string `json:"title"`
	UnitPrice int64  `json:"unitPrice"`
	Quantity  int    `json:"quantity"`
}
type marketOrderEvent struct {
	Status       string  `json:"status"`
	ActorRole    *string `json:"actorRole"`
	TrackingCode string  `json:"trackingCode,omitempty"`
	CreatedAt    string  `json:"createdAt"`
}

var errOrderStock = errors.New("order stock unavailable")

// All callers lock products in ascending order. The order row is locked by
// the transition caller; checkout already locks the same products by id.
func adjustOrderStock(ctx context.Context, tx pgx.Tx, order int64, reserve bool) error {
	rows, e := tx.Query(ctx, `SELECT p.id,p.stock,i.quantity FROM market_order_items i JOIN market_products p ON p.id=i.product_id
 WHERE i.order_id=$1 ORDER BY p.id FOR UPDATE OF p`, order)
	if e != nil {
		return e
	}
	var ids, deltas []int64
	unavailable := false
	for rows.Next() {
		var id, stock, qty int64
		if e = rows.Scan(&id, &stock, &qty); e != nil {
			rows.Close()
			return e
		}
		if reserve && stock < qty {
			unavailable = true
		}
		if reserve {
			qty = -qty
		}
		ids = append(ids, id)
		deltas = append(deltas, qty)
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		return e
	}
	if len(ids) == 0 || unavailable {
		return errOrderStock
	}
	if len(ids) == 1 {
		_, e = tx.Exec(ctx, "UPDATE market_products SET stock=stock+$2,updated_at=NOW() WHERE id=$1", ids[0], deltas[0])
		return e
	}
	_, e = tx.Exec(ctx, `UPDATE market_products p SET stock=p.stock+x.delta,updated_at=NOW()
 FROM unnest($1::bigint[],$2::bigint[]) AS x(id,delta) WHERE p.id=x.id`, ids, deltas)
	return e
}

func (s *server) marketOrderDetail(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	ctx := r.Context()
	tx, e := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var o marketOrder
	e = tx.QueryRow(ctx, `SELECT id,buyer_id,seller_id,amount_total,price_unit,status,created_at::text,tracking_code,inventory_reserved FROM market_orders WHERE id=$1 AND (buyer_id=$2 OR seller_id=$2)`, id, marketUser(r)).Scan(&o.ID, &o.BuyerID, &o.SellerID, &o.AmountTotal, &o.PriceUnit, &o.Status, &o.CreatedAt, &o.TrackingCode, &o.InventoryReserved)
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 404, "order not found")
		return
	}
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	items := []marketOrderItem{}
	rows, e := tx.Query(ctx, "SELECT product_id,title,unit_price,quantity FROM market_order_items WHERE order_id=$1 ORDER BY product_id", id)
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	for rows.Next() {
		var x marketOrderItem
		if e = rows.Scan(&x.ProductID, &x.Title, &x.UnitPrice, &x.Quantity); e != nil {
			rows.Close()
			httpx.Error(w, 503, "order unavailable")
			return
		}
		items = append(items, x)
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	history := []marketOrderEvent{}
	rows, e = tx.Query(ctx, "SELECT status,actor_role,tracking_code,created_at::text FROM market_order_history WHERE order_id=$1 ORDER BY id", id)
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	for rows.Next() {
		var x marketOrderEvent
		if e = rows.Scan(&x.Status, &x.ActorRole, &x.TrackingCode, &x.CreatedAt); e != nil {
			rows.Close()
			httpx.Error(w, 503, "order unavailable")
			return
		}
		history = append(history, x)
	}
	e = rows.Err()
	rows.Close()
	if e != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	httpx.JSON(w, 200, struct {
		marketOrder
		Items   []marketOrderItem  `json:"items"`
		History []marketOrderEvent `json:"history"`
	}{o, items, history})
}

func validOrderAction(status string) bool {
	switch status {
	case marketOrderConfirmed, marketOrderShipping, marketOrderReceived, marketOrderCancelled:
		return true
	}
	return false
}
func (s *server) marketOrderStatus(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := marketID(r)
	if !ok {
		httpx.Error(w, 400, "invalid id")
		return
	}
	var in struct {
		Status       string `json:"status"`
		TrackingCode string `json:"trackingCode"`
	}
	if !marketBody(w, r, &in) {
		return
	}
	in.TrackingCode = strings.TrimSpace(in.TrackingCode)
	if !validOrderAction(in.Status) || utf8.RuneCountInString(in.TrackingCode) > 120 || strings.IndexFunc(in.TrackingCode, unicode.IsControl) >= 0 ||
		(in.Status == marketOrderShipping) != (in.TrackingCode != "") {
		httpx.Error(w, 400, "invalid order status or tracking code")
		return
	}
	viewer := marketUser(r)
	ctx := r.Context()
	tx, e := s.db.Begin(ctx)
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var o marketOrder
	e = tx.QueryRow(ctx, `SELECT id,buyer_id,seller_id,amount_total,price_unit,status,created_at::text,tracking_code,inventory_reserved FROM market_orders
 WHERE id=$1 AND (buyer_id=$2 OR seller_id=$2) FOR UPDATE`, id, viewer).Scan(&o.ID, &o.BuyerID, &o.SellerID, &o.AmountTotal, &o.PriceUnit, &o.Status, &o.CreatedAt, &o.TrackingCode, &o.InventoryReserved)
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 404, "order not found")
		return
	}
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	role := "buyer"
	if viewer == o.SellerID {
		role = "seller"
	}
	if ((in.Status == marketOrderConfirmed || in.Status == marketOrderShipping) && role != "seller") || (in.Status == marketOrderReceived && role != "buyer") {
		httpx.Error(w, 403, "order action not allowed")
		return
	}
	if o.Status == in.Status {
		if in.Status == marketOrderShipping && in.TrackingCode != o.TrackingCode {
			httpx.Error(w, 409, "order already shipping")
			return
		}
		if tx.Commit(ctx) != nil {
			httpx.Error(w, 503, "order unavailable")
			return
		}
		httpx.JSON(w, 200, o)
		return
	}
	valid := (o.Status == marketOrderPending && (in.Status == marketOrderConfirmed || in.Status == marketOrderCancelled)) ||
		(o.Status == marketOrderConfirmed && (in.Status == marketOrderShipping || in.Status == marketOrderCancelled)) ||
		(o.Status == marketOrderShipping && in.Status == marketOrderReceived)
	if !valid {
		httpx.Error(w, 409, "invalid order transition")
		return
	}
	// Migrated preview orders did not hold stock. Confirming one must reserve
	// available items now; cancellation cannot credit stock never deducted.
	if in.Status == marketOrderConfirmed && !o.InventoryReserved {
		if e = adjustOrderStock(ctx, tx, id, true); e != nil {
			if errors.Is(e, errOrderStock) {
				httpx.Error(w, 409, "order stock unavailable")
			} else {
				httpx.Error(w, 503, "order unavailable")
			}
			return
		}
		o.InventoryReserved = true
	}
	if in.Status == marketOrderCancelled && o.InventoryReserved {
		if e = adjustOrderStock(ctx, tx, id, false); e != nil {
			httpx.Error(w, 503, "order unavailable")
			return
		}
		o.InventoryReserved = false
	}
	if in.Status == marketOrderShipping {
		o.TrackingCode = in.TrackingCode
		o.InventoryReserved = false
	}
	if _, e = tx.Exec(ctx, "UPDATE market_orders SET status=$2,tracking_code=$3,inventory_reserved=$4 WHERE id=$1", id, in.Status, o.TrackingCode, o.InventoryReserved); e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	if _, e = tx.Exec(ctx, "INSERT INTO market_order_history(order_id,status,actor_role,tracking_code) VALUES($1,$2,$3,$4)", id, in.Status, role, o.TrackingCode); e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	notice, e := insertMarketOrderNotice(ctx, tx, id, "buyer", role, in.Status)
	if e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	notices := []int64{notice}
	if in.Status == marketOrderCancelled && role == "buyer" {
		notice, e = insertMarketOrderNotice(ctx, tx, id, "seller", role, in.Status)
		if e != nil {
			httpx.Error(w, 503, "order unavailable")
			return
		}
		notices = append(notices, notice)
	}
	if e = tx.Commit(ctx); e != nil {
		httpx.Error(w, 503, "order unavailable")
		return
	}
	s.publishMarketOrderNotices(ctx, notices)
	o.Status = in.Status
	httpx.JSON(w, 200, o)
}
