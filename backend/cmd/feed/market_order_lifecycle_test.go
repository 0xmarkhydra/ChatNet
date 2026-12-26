package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketOrderLifecycleIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "orders-fixture"
	var ids [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("order_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	// Remove orders before seller products/users; the old seller FK is restrict.
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", ids[0])
	var product int64
	if e = db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'fixture product',100,'VND',2,'published') RETURNING id", ids[0]).Scan(&product); e != nil {
		t.Fatal(e)
	}
	stock := func(want int) {
		t.Helper()
		var n int
		if e := db.QueryRow(ctx, "SELECT stock FROM market_products WHERE id=$1", product).Scan(&n); e != nil || n != want {
			t.Fatalf("stock=%d want=%d %v", n, want, e)
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	const base = "/api/marketplace/orders"
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s actor%d: got%d want%d %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	cart := fmt.Sprintf("/api/marketplace/cart/%d", product)
	checkout := func(key string) string { return fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":%q}`, ids[0], key) }
	path := func(id int64) string { return fmt.Sprintf("%s/%d", base, id) }
	var order marketOrder
	parse := func(raw []byte) marketOrder {
		t.Helper()
		var o marketOrder
		if e := json.Unmarshal(raw, &o); e != nil || o.ID <= 0 {
			t.Fatal("order response", e, string(raw))
		}
		return o
	}
	const confirm = `{"status":"confirmed"}`
	const cancelOrder = `{"status":"cancelled"}`
	const ship = `{"status":"shipping","trackingCode":"FIXTURE-123"}`
	const receive = `{"status":"received"}`
	call(-1, "POST", base, checkout("unauthenticated"), 401)
	call(1, "PUT", cart, `{"quantity":2}`, 204)
	call(2, "PUT", cart, `{"quantity":2}`, 204)
	var wg sync.WaitGroup
	type answer struct {
		actor int
		w     *httptest.ResponseRecorder
	}
	out := make(chan answer, 2)
	for _, i := range []int{1, 2} {
		wg.Add(1)
		go func(actor int) {
			defer wg.Done()
			out <- answer{actor, req(actor, "POST", base, checkout(fmt.Sprintf("reserve-%d", actor)))}
		}(i)
	}
	wg.Wait()
	close(out)
	winner := 0
	losers := 0
	for a := range out {
		if a.w.Code == 201 {
			if winner != 0 {
				t.Fatal("oversold")
			}
			winner = a.actor
			order = parse(a.w.Body.Bytes())
		} else if a.w.Code == 409 {
			losers++
		} else {
			t.Fatal("unexpected checkout status", a.w.Code, a.w.Body.String())
		}
	}
	if winner == 0 || losers != 1 || !order.InventoryReserved || order.Status != marketOrderPending {
		t.Fatal("reservation", order, losers)
	}
	stock(0)
	if got := parse(call(winner, "POST", base, checkout(fmt.Sprintf("reserve-%d", winner)), 200)); got.ID != order.ID {
		t.Fatal("idempotency")
	}
	stock(0)
	call(3, "GET", path(order.ID), "", 404)
	call(3, "PUT", path(order.ID)+"/status", cancelOrder, 404)
	call(winner, "PUT", path(order.ID)+"/status", confirm, 403)
	statuses := make(chan int, 2)
	wg.Add(2)
	go func() { defer wg.Done(); statuses <- req(0, "PUT", path(order.ID)+"/status", confirm).Code }()
	go func() { defer wg.Done(); statuses <- req(winner, "PUT", path(order.ID)+"/status", cancelOrder).Code }()
	wg.Wait()
	close(statuses)
	for status := range statuses {
		if status != 200 && status != 409 {
			t.Fatal("transition race", status)
		}
	}
	stock(2)
	if o := parse(call(winner, "PUT", path(order.ID)+"/status", cancelOrder, 200)); o.Status != marketOrderCancelled || o.InventoryReserved {
		t.Fatal("cancel not idempotent", o)
	}
	stock(2)
	if got := parse(call(winner, "POST", base, checkout(fmt.Sprintf("reserve-%d", winner)), 200)); got.Status != marketOrderCancelled || got.ID != order.ID {
		t.Fatal("stale retry", got)
	}
	var cancelledEvents int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM market_order_history WHERE order_id=$1 AND status='cancelled'", order.ID).Scan(&cancelledEvents); e != nil || cancelledEvents != 1 {
		t.Fatal("duplicate cancellation", cancelledEvents, e)
	}
	// Preview-era orders were never reserved. Cancel must not increase stock;
	// confirmation may reserve once, after checking available inventory.
	legacy := func(key string) int64 {
		t.Helper()
		var id int64
		if e := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit) VALUES($1,$2,$3,100,'VND') RETURNING id", ids[1], ids[0], key).Scan(&id); e != nil {
			t.Fatal(e)
		}
		exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'fixture',100,1)", id, product)
		exec("INSERT INTO market_order_history(order_id,status) VALUES($1,'pending_confirmation')", id)
		return id
	}
	old := legacy("legacy-cancel")
	call(1, "PUT", path(old)+"/status", cancelOrder, 200)
	stock(2)
	old = legacy("legacy-confirm")
	sales := func(actor int, query string) []marketSellerOrder {
		t.Helper()
		var out struct{ Orders []marketSellerOrder }
		if e := json.Unmarshal(call(actor, "GET", base+"/seller"+query, "", 200), &out); e != nil {
			t.Fatal(e)
		}
		return out.Orders
	}
	var buyerName string
	if e = db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", ids[1]).Scan(&buyerName); e != nil {
		t.Fatal(e)
	}
	pending := sales(0, "?status=pending_confirmation")
	if len(pending) != 1 || pending[0].ID != old || pending[0].BuyerName != buyerName || pending[0].BuyerUsername != buyerName ||
		len(pending[0].Items) != 1 || pending[0].Items[0] != (marketOrderItem{ProductID: product, Title: "fixture", UnitPrice: 100, Quantity: 1}) {
		t.Fatal("seller order", pending)
	}
	if all := sales(0, ""); len(all) != 3 || all[0].ID != old {
		t.Fatal("seller orders", all)
	}
	// The buyer and a stranger get their own, empty, sales list.
	if len(sales(1, "")) != 0 || len(sales(3, "")) != 0 {
		t.Fatal("seller orders leaked")
	}
	if raw := string(call(1, "GET", base, "", 200)); !strings.Contains(raw, fmt.Sprintf(`"id":%d,`, old)) || strings.Contains(raw, "buyerName") {
		t.Fatal("buyer order list changed", raw)
	}
	call(0, "GET", base+"/seller?status=unknown", "", 400)
	call(0, "PUT", path(old)+"/status", confirm, 200)
	if len(sales(0, "?status=pending_confirmation")) != 0 {
		t.Fatal("confirmed order still pending")
	}
	stock(1)
	call(1, "PUT", path(old)+"/status", cancelOrder, 200)
	stock(2)
	// Normal lifecycle. Only seller can confirm/ship, only buyer can receive.
	call(1, "PUT", cart, `{"quantity":1}`, 204)
	order = parse(call(1, "POST", base, checkout("normal-order"), 201))
	stock(1)
	call(0, "PUT", path(order.ID)+"/status", ship, 409)
	call(1, "PUT", path(order.ID)+"/status", receive, 409)
	call(0, "PUT", path(order.ID)+"/status", confirm, 200)
	call(1, "PUT", path(order.ID)+"/status", ship, 403)
	call(0, "PUT", path(order.ID)+"/status", `{"status":"shipping"}`, 400)
	call(0, "PUT", path(order.ID)+"/status", ship, 200)
	stock(1)
	call(1, "PUT", path(order.ID)+"/status", cancelOrder, 409)
	call(0, "PUT", path(order.ID)+"/status", receive, 403)
	call(1, "PUT", path(order.ID)+"/status", receive, 200)
	stock(1)
	var detail struct {
		marketOrder
		Items   []marketOrderItem
		History []marketOrderEvent
	}
	if e = json.Unmarshal(call(0, "GET", path(order.ID), "", 200), &detail); e != nil {
		t.Fatal(e)
	}
	if detail.Status != marketOrderReceived || detail.TrackingCode != "FIXTURE-123" || len(detail.Items) != 1 || len(detail.History) != 4 {
		t.Fatal("missing history", detail)
	}
	for i, want := range []string{marketOrderPending, marketOrderConfirmed, marketOrderShipping, marketOrderReceived} {
		if detail.History[i].Status != want {
			t.Fatal("history order", detail.History)
		}
	}
	for actor, url := range map[int]string{0: base + "/seller", 1: base} {
		var list struct{ Orders []marketOrder }
		if e = json.Unmarshal(call(actor, "GET", url, "", 200), &list); e != nil {
			t.Fatal(e)
		}
		found := false
		for _, o := range list.Orders {
			if o.ID == order.ID {
				found = true
			}
		}
		if !found {
			t.Fatal("order list missing", actor)
		}
	}
	call(3, "GET", path(order.ID), "", 404)
}
