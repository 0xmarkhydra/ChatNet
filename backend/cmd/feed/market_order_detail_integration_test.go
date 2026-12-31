package main

import (
	"bytes"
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

func TestMarketOrderDetailSnapshotIntegration(t *testing.T) {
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
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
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
	const secret = "order-detail-fixture"
	var ids [3]int64
	var tokens [3]string
	var sessionKeys []string
	defer func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if len(sessionKeys) == 0 {
			return
		}
		if err := rdb.Del(c, sessionKeys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(c, sessionKeys...).Result(); err != nil || n != 0 {
			t.Fatalf("fixture session keys remain: %d %v", n, err)
		}
	}()
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("order_detail_%d_%d", stamp, i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer func(id int64) { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) }(ids[i])
		sid := uuid.NewString()
		keys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
		if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
			t.Fatalf("fixture session key collision: %d %v", n, err)
		}
		sessionKeys = append(sessionKeys, keys...)
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	buyer, seller := ids[0], ids[1]
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", seller)
	const price int64 = 9007199254740993
	var products [2]int64
	for i := range products {
		if err := db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Current title',10,'VND',500,'published') RETURNING id", seller).Scan(&products[i]); err != nil {
			t.Fatal(err)
		}
	}
	var id, empty, other int64
	create := func(key, status, tracking string, owner int64, out *int64) (created string) {
		t.Helper()
		if err := db.QueryRow(ctx, `INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,tracking_code,inventory_reserved,created_at)
 VALUES($1,$2,$3,$4,'VND',$5,$6,false,'2021-05-02T12:34:56.123456Z') RETURNING id,created_at::text`, owner, seller, key, price, status, tracking).Scan(out, &created); err != nil {
			t.Fatal(err)
		}
		return
	}
	const tracking = "運送 🚀 <&>"
	created := create("detail", "received", tracking, buyer, &id)
	emptyCreated := create("empty", "pending_confirmation", "", buyer, &empty)
	create("other", "pending_confirmation", "", ids[2], &other)
	const title = "Hàng \"Nhật\" <&> / \\ 日本 🚀"
	// Insert in reverse order; purchase snapshots are not current catalog data.
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,$3,$4,2),($1,$5,'Snapshot first',$6,1),($7,$5,'other private item',1,1)", id, products[1], title, price, products[0], price-1, other)
	var times [3]string
	for i, x := range []struct {
		status         string
		actor          *string
		tracking, time string
	}{
		{"pending_confirmation", nil, "", "2021-05-02T12:34:56.123456Z"},
		{"shipping", new(string), tracking, "2021-05-01T12:34:56.000001Z"},
		{"received", new(string), tracking, "2021-04-30T12:34:56.999999Z"},
	} {
		if i == 1 {
			*x.actor = "seller"
		}
		if i == 2 {
			*x.actor = "buyer"
		}
		if err := db.QueryRow(ctx, "INSERT INTO market_order_history(order_id,status,actor_role,tracking_code,created_at) VALUES($1,$2,$3,$4,$5::text::timestamptz) RETURNING created_at::text", id, x.status, x.actor, x.tracking, x.time).Scan(&times[i]); err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO market_order_history(order_id,status,actor_role) VALUES($1,'pending_confirmation',NULL)", other)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	call := func(path string, actor int) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", "/api/marketplace/orders/"+path, nil).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	sellerRole, buyerRole := "seller", "buyer"
	type detail struct {
		marketOrder
		Items   []marketOrderItem  `json:"items"`
		History []marketOrderEvent `json:"history"`
	}
	expected := detail{marketOrder: marketOrder{ID: id, BuyerID: buyer, SellerID: seller, AmountTotal: price, PriceUnit: "VND", Status: "received", CreatedAt: created, TrackingCode: tracking}, Items: []marketOrderItem{{ProductID: products[0], Title: "Snapshot first", UnitPrice: price - 1, Quantity: 1}, {ProductID: products[1], Title: title, UnitPrice: price, Quantity: 2}}, History: []marketOrderEvent{{Status: "pending_confirmation", CreatedAt: times[0]}, {Status: "shipping", ActorRole: &sellerRole, TrackingCode: tracking, CreatedAt: times[1]}, {Status: "received", ActorRole: &buyerRole, TrackingCode: tracking, CreatedAt: times[2]}}}
	emptyExpected := detail{marketOrder: marketOrder{ID: empty, BuyerID: buyer, SellerID: seller, AmountTotal: price, PriceUnit: "VND", Status: "pending_confirmation", CreatedAt: emptyCreated}, Items: []marketOrderItem{}, History: []marketOrderEvent{}}
	checkDetails := func() {
		t.Helper()
		for _, want := range []detail{expected, emptyExpected} {
			encoded, err := json.Marshal(want)
			if err != nil {
				t.Fatal(err)
			}
			for _, actor := range []int{0, 1} {
				w := call(fmt.Sprint(want.ID), actor)
				if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" || !bytes.Equal(bytes.TrimSpace(w.Body.Bytes()), encoded) {
					t.Fatalf("detail %d actor %d HTTP%d response mismatch", want.ID, actor, w.Code)
				}
			}
		}
	}
	checkDetails()
	// Change only the synthetic current catalog. Historic order projections
	// are immutable purchase snapshots, even after archive, repricing, and
	// migration replay.
	exec("UPDATE market_products SET title='New catalog title',price_amount=1,stock=0,status='archived' WHERE id=$1", products[0])
	exec("UPDATE market_products SET title='Repriced title',price_amount=9223372036854775807,stock=19 WHERE id=$1", products[1])
	checkDetails()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// Migration 078 deliberately backfills the missing initial event for
	// legacy orders. The original order already has it; the empty fixture
	// gains exactly one event with its original creation timestamp.
	emptyExpected.History = []marketOrderEvent{{Status: "pending_confirmation", CreatedAt: emptyCreated}}
	checkDetails()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	checkDetails()
	exec("UPDATE market_products SET title='Current title',price_amount=10,stock=500,status='published' WHERE id=ANY($1)", products[:])
	checkDetails()
	for _, x := range []struct {
		path        string
		actor, want int
	}{
		{fmt.Sprint(id), 2, 404}, {fmt.Sprint(empty), 2, 404}, {fmt.Sprint(other), 0, 404},
		{"9223372036854775807", 0, 404}, {"0", 0, 400}, {"abc", 0, 400}, {"-1", 0, 400}, {fmt.Sprint(id), -1, 401},
	} {
		w := call(x.path, x.actor)
		if w.Code != x.want {
			t.Fatalf("bad request status=%d want=%d", w.Code, x.want)
		}
		if strings.Contains(w.Body.String(), title) || strings.Contains(w.Body.String(), "other private item") {
			t.Fatal("private order data returned")
		}
		if x.actor >= 0 && w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("missing private cache policy")
		}
	}
}
