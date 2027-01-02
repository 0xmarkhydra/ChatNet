package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type orderPushTransport func(*http.Request) (*http.Response, error)

func (f orderPushTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestMarketOrderNotificationsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable test database required")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [3]int64
	var tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "market-notice-fixture"
	for i := range ids {
		name := fmt.Sprintf("mn_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name, ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", ids[0])
	var product int64
	if err = db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'private fixture product',150,'VND',3,'published') RETURNING id", ids[0]).Scan(&product); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := s.routes()
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s actor %d got %d want %d: %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	const base = "/api/marketplace/orders"
	checkout := func(key string, status int) int64 {
		t.Helper()
		var order marketOrder
		if err := json.Unmarshal(req(1, "POST", base, fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":%q,"cartSignature":"%d:1"}`, ids[0], key, product), status), &order); err != nil || order.ID <= 0 {
			t.Fatal(order, err)
		}
		return order.ID
	}
	status := func(actor int, id int64, body string, code int) {
		t.Helper()
		req(actor, "PUT", fmt.Sprintf("%s/%d/status", base, id), body, code)
	}
	inbox := func(actor int, order int64) []postMention {
		t.Helper()
		var items []postMention
		raw := req(actor, "GET", "/api/feed/mentions", "", 200)
		if strings.Contains(string(raw), "private fixture product") {
			t.Fatal("notice leaked product content")
		}
		if err := json.Unmarshal(raw, &items); err != nil {
			t.Fatal(err)
		}
		out := []postMention{}
		for _, item := range items {
			if item.OrderID == order {
				if item.Kind != "order_status" {
					t.Fatal(item)
				}
				out = append(out, item)
			}
		}
		return out
	}
	check := func(actor int, order int64, want int) {
		t.Helper()
		if len(inbox(actor, order)) != want {
			t.Fatalf("order %d actor %d expected %d", order, actor, want)
		}
	}
	addToCart := func() {
		t.Helper()
		req(1, "PUT", fmt.Sprintf("/api/marketplace/cart/%d", product), `{"quantity":1}`, 204)
	}
	addToCart()
	req(1, "POST", base, fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":"notice-mismatch","cartSignature":"%d:2"}`, ids[0], product), 409)
	order := checkout("notice-1", 201)
	if checkout("notice-1", 200) != order {
		t.Fatal("duplicate checkout")
	}
	// The ordered lines left the cart, so a new checkout key orders nothing.
	req(1, "POST", base, fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":"notice-1-again"}`, ids[0]), 409)
	var inCart, stock int
	if err = db.QueryRow(ctx, "SELECT (SELECT count(*) FROM market_cart_items WHERE buyer_id=$1),(SELECT stock FROM market_products WHERE id=$2)", ids[1], product).Scan(&inCart, &stock); err != nil || inCart != 0 || stock != 2 {
		t.Fatal("cart after checkout", inCart, stock, err)
	}
	check(0, order, 1)
	check(1, order, 0)
	check(2, order, 0)
	initial := inbox(0, order)[0]
	if initial.OrderStatus != marketOrderPending {
		t.Fatal(initial)
	}
	req(2, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", initial.ID), "", 404)
	req(0, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", initial.ID), "", 204)
	const confirm = `{"status":"confirmed"}`
	const ship = `{"status":"shipping","trackingCode":"FIXTURE"}`
	const receive = `{"status":"received"}`
	const cancelOrder = `{"status":"cancelled"}`
	status(0, order, ship, 409)
	check(1, order, 0)
	status(0, order, confirm, 200)
	status(0, order, confirm, 200)
	status(0, order, ship, 200)
	status(0, order, ship, 200)
	status(1, order, receive, 200)
	status(1, order, receive, 200)
	check(0, order, 1)
	check(1, order, 3)
	check(2, order, 0)
	if got := inbox(1, order); got[0].OrderStatus != marketOrderReceived || got[1].OrderStatus != marketOrderShipping || got[2].OrderStatus != marketOrderConfirmed {
		t.Fatal(got)
	}
	addToCart()
	second := checkout("notice-2", 201)
	status(1, second, cancelOrder, 200)
	status(1, second, cancelOrder, 200)
	check(0, second, 2)
	check(1, second, 1)
	check(2, second, 0)
	addToCart()
	third := checkout("notice-3", 201)
	// A deferred constraint trigger fails only at commit, after the order update,
	// history and notification inserts. All three must roll back together.
	exec(fmt.Sprintf(`CREATE FUNCTION fixture_order_notice_rollback() RETURNS trigger LANGUAGE plpgsql AS $f$ BEGIN IF NEW.order_id=%d AND NEW.status IN ('confirmed','cancelled') THEN RAISE EXCEPTION 'fixture commit failure'; END IF; RETURN NEW; END $f$`, third))
	exec("CREATE CONSTRAINT TRIGGER fixture_order_notice_rollback AFTER INSERT ON market_order_notifications DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_order_notice_rollback()")
	defer db.Exec(context.Background(), "DROP TRIGGER IF EXISTS fixture_order_notice_rollback ON market_order_notifications; DROP FUNCTION IF EXISTS fixture_order_notice_rollback()")
	// Cancellation also restores inventory and inserts a seller notice. A
	// failed commit must preserve the reservation and both inboxes.
	var reservedBefore int
	if err = db.QueryRow(ctx, "SELECT stock FROM market_products WHERE id=$1", product).Scan(&reservedBefore); err != nil {
		t.Fatal(err)
	}
	status(1, third, cancelOrder, 503)
	check(0, third, 1)
	check(1, third, 0)
	var reservation bool
	var afterStock, cancelledHistory int
	var afterStatus string
	if err = db.QueryRow(ctx, `SELECT o.status,o.inventory_reserved,p.stock,
 (SELECT count(*) FROM market_order_history WHERE order_id=o.id AND status='cancelled')
 FROM market_orders o CROSS JOIN market_products p WHERE o.id=$1 AND p.id=$2`, third, product).Scan(&afterStatus, &reservation, &afterStock, &cancelledHistory); err != nil ||
		afterStatus != marketOrderPending || !reservation || afterStock != reservedBefore || cancelledHistory != 0 {
		t.Fatalf("cancellation rollback: status=%s reserved=%t stock=%d want=%d history=%d err=%v", afterStatus, reservation, afterStock, reservedBefore, cancelledHistory, err)
	}
	status(0, third, confirm, 503)
	check(1, third, 0)
	var actual string
	var history int
	if err = db.QueryRow(ctx, "SELECT status FROM market_orders WHERE id=$1", third).Scan(&actual); err != nil || actual != marketOrderPending {
		t.Fatal("transaction did not roll back", actual, err)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM market_order_history WHERE order_id=$1 AND status='confirmed'", third).Scan(&history); err != nil || history != 0 {
		t.Fatal("orphan order history", history, err)
	}
	exec("DROP TRIGGER fixture_order_notice_rollback ON market_order_notifications")
	exec("DROP FUNCTION fixture_order_notice_rollback()")
	var push struct {
		Data struct {
			OrderID, NotificationID int64
			NotificationSource      string
		}
	}
	old := http.DefaultTransport
	http.DefaultTransport = orderPushTransport(func(r *http.Request) (*http.Response, error) {
		if err := json.NewDecoder(r.Body).Decode(&push); err != nil {
			return nil, err
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader("{}")), Header: make(http.Header)}, nil
	})
	defer func() { http.DefaultTransport = old }()
	s.push = onesignalx.New("fixture", "fixture")
	exec("INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1::uuid,$2)", uuid.NewString(), ids[1])
	status(0, third, confirm, 200)
	check(1, third, 1)
	// The push names the exact inbox row the buyer can mark as read.
	if push.Data.OrderID != third || push.Data.NotificationID != inbox(1, third)[0].ID {
		t.Fatal("order push data", push)
	}
	read := fmt.Sprintf("/api/feed/notifications/%s/%d/read", push.Data.NotificationSource, push.Data.NotificationID)
	req(2, "POST", read, "", 404)
	req(1, "POST", read, "", 204)
}
