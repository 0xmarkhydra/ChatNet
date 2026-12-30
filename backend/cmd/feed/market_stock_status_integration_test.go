package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketStockStatusBatchIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable test database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const secret = "stock-status-fixture"
	var ids [3]int64
	var tokens [3]string
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	count := func(want int, q string, args ...any) {
		t.Helper()
		var got int
		if err := db.QueryRow(ctx, q, args...).Scan(&got); err != nil || got != want {
			t.Fatalf("count=%d want=%d err=%v", got, want, err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("stock_status_%d_%d", stamp, i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer func(id int64) { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) }(ids[i])
		sid := uuid.NewString()
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)
		if n, e := rdb.Exists(ctx, active, revoked).Result(); e != nil || n != 0 {
			t.Fatal("fixture session cache unavailable", e)
		}
		defer func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if e := rdb.Del(c, active, revoked).Err(); e != nil {
				t.Error(e)
				return
			}
			if n, e := rdb.Exists(c, active, revoked).Result(); e != nil || n != 0 {
				t.Error("fixture session keys remain", e)
			}
		}()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	buyer, seller := ids[0], ids[1]
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", seller)
	const n = 200
	exec(`INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status)
 SELECT $1,'Fixture '||i,100+i,'VND',1+i%5,'published' FROM generate_series(1,$2::int)i`, seller, n)
	var last, total int64
	if err = db.QueryRow(ctx, "SELECT max(id),sum(stock*price_amount) FROM market_products WHERE seller_id=$1", seller).Scan(&last, &total); err != nil {
		t.Fatal(err)
	}
	create := func(key string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,$3,$4,'VND','pending_confirmation',false) RETURNING id", buyer, seller, key, total).Scan(&id); err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) SELECT $1,id,title,price_amount,stock FROM market_products WHERE seller_id=$2", id, seller)
		exec("INSERT INTO market_order_history(order_id,status,actor_role) VALUES($1,'pending_confirmation',NULL)", id)
		return id
	}
	id := create("stock-test")
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	type res struct {
		code  int
		order marketOrder
	}
	call := func(id int64, actor int, status string) res {
		r := httptest.NewRequest("PUT", fmt.Sprintf("/api/marketplace/orders/%d/status", id), strings.NewReader(fmt.Sprintf(`{"status":%q}`, status))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		var o marketOrder
		_ = json.Unmarshal(w.Body.Bytes(), &o)
		return res{w.Code, o}
	}
	wantCode := func(id int64, actor int, status string, want int) {
		t.Helper()
		if r := call(id, actor, status); r.code != want {
			t.Fatalf("status %s actor %d HTTP%d want%d", status, actor, r.code, want)
		}
	}
	state := func(id int64, status string, reserved bool, hist, notices int) {
		t.Helper()
		count(1, "SELECT count(*) FROM market_orders WHERE id=$1 AND status=$2 AND inventory_reserved=$3", id, status, reserved)
		count(hist, "SELECT count(*) FROM market_order_history WHERE order_id=$1", id)
		count(notices, "SELECT count(*) FROM market_order_notifications WHERE order_id=$1", id)
	}
	stock := func(id int64, want int, q string) {
		t.Helper()
		count(want, "SELECT count(*) FROM market_products p JOIN market_order_items i ON p.id=i.product_id WHERE i.order_id=$1 AND "+q, id)
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(buyer), authx.UserChannel(seller), authx.UserChannel(ids[2]))
	defer sub.Close()
	for range ids {
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	// Handlers publish synchronously. A marker on the same subscription
	// observes every preceding event without an arbitrary quiet period.
	takeEvents := func(recipients ...int64) {
		t.Helper()
		pending := make(map[string]bool, len(recipients))
		for _, id := range recipients {
			pending[authx.UserChannel(id)] = true
		}
		wait, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		channel, marker := authx.UserChannel(buyer), "stock-fixture-"+uuid.NewString()
		if n, e := rdb.Publish(wait, channel, marker).Result(); e != nil || n != 1 {
			t.Fatalf("stock marker subscribers=%d: %v", n, e)
		}
		for {
			ev, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if ev.Channel == channel && ev.Payload == marker {
				break
			}
			if !pending[ev.Channel] || ev.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
				t.Fatalf("unexpected or duplicate stock notification: %v", ev)
			}
			delete(pending, ev.Channel)
		}
		if len(pending) != 0 {
			t.Fatal("missing stock notification recipients", pending)
		}
	}
	wantCode(id, 2, "confirmed", 404)
	wantCode(id, 0, "confirmed", 403)
	exec("UPDATE market_products SET stock=0 WHERE id=$1", last)
	wantCode(id, 1, "confirmed", 409)
	state(id, marketOrderPending, false, 1, 0)
	stock(id, n-1, "p.stock=i.quantity")
	takeEvents()
	exec("UPDATE market_products p SET stock=i.quantity FROM market_order_items i WHERE i.order_id=$1 AND p.id=i.product_id AND p.id=$2", id, last)
	retry := func(actor int, status string, reserved bool) {
		t.Helper()
		out := make(chan res, 2)
		for i := 0; i < 2; i++ {
			go func() { out <- call(id, actor, status) }()
		}
		for i := 0; i < 2; i++ {
			r := <-out
			if r.code != 200 || r.order.ID != id || r.order.Status != status || r.order.InventoryReserved != reserved {
				t.Fatalf("retry %s HTTP%d", status, r.code)
			}
		}
	}
	retry(1, marketOrderConfirmed, true)
	state(id, marketOrderConfirmed, true, 2, 1)
	stock(id, n, "p.stock=0")
	takeEvents(buyer)
	// Overflow on the last product must roll back all earlier credits.
	exec("UPDATE market_products SET stock=2147483647 WHERE id=$1", last)
	wantCode(id, 0, "cancelled", 503)
	state(id, marketOrderConfirmed, true, 2, 1)
	stock(id, n-1, "p.stock=0")
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=2147483647", last)
	takeEvents()
	exec("UPDATE market_products SET stock=0 WHERE id=$1", last)
	retry(0, marketOrderCancelled, false)
	state(id, marketOrderCancelled, false, 3, 3)
	stock(id, n, "p.stock=i.quantity")
	takeEvents(buyer, seller)
	// An unreserved legacy order can be cancelled without adding inventory.
	legacy := create("stock-legacy-cancel")
	wantCode(legacy, 0, "cancelled", 200)
	state(legacy, marketOrderCancelled, false, 2, 2)
	stock(legacy, n, "p.stock=i.quantity")
	takeEvents(buyer, seller)
	// Both the previously reserved order and the legacy unreserved order
	// must remain terminal across upgrades, without a second stock credit.
	snapshot := func() string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
		 'products',(SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM market_products p WHERE seller_id=$1),
		 'orders',(SELECT jsonb_agg(to_jsonb(o) ORDER BY id) FROM market_orders o WHERE seller_id=$1),
		 'items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY order_id,product_id) FROM market_order_items i WHERE order_id IN ($2,$3)),
		 'history',(SELECT jsonb_agg(to_jsonb(h) ORDER BY id) FROM market_order_history h WHERE order_id IN ($2,$3)),
		 'notifications',(SELECT jsonb_agg(to_jsonb(n) ORDER BY id) FROM market_order_notifications n WHERE order_id IN ($2,$3)))::text`, seller, id, legacy).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	before := snapshot()
	for i := 0; i < 2; i++ {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	for _, cancelled := range []int64{id, legacy} {
		for _, actor := range []int{0, 1} {
			r := call(cancelled, actor, marketOrderCancelled)
			if r.code != 200 || r.order.ID != cancelled || r.order.Status != marketOrderCancelled || r.order.InventoryReserved {
				t.Fatal("cancelled order replay changed terminal state", cancelled, actor)
			}
		}
		stock(cancelled, n, "p.stock=i.quantity")
	}
	takeEvents()
	if snapshot() != before {
		t.Fatal("migration or cancel replay changed stock, order history or notifications")
	}
}
