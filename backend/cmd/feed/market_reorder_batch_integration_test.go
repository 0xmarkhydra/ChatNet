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

func TestMarketReorderBatchIntegration(t *testing.T) {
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
	const secret = "reorder-batch-fixture"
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
		name := fmt.Sprintf("reorder_batch_%d_%d", stamp, i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer func(id int64) { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) }(ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	buyer, seller, outsider := ids[0], ids[1], ids[2]
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", seller)
	const n = 200
	exec(`INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status)
 SELECT $1,'Current '||i,100,'VND',10,'published' FROM generate_series(1,$2::int)i`, seller, n)
	var products []int64
	if err := db.QueryRow(ctx, "SELECT array_agg(id ORDER BY id) FROM market_products WHERE seller_id=$1", seller).Scan(&products); err != nil || len(products) != n {
		t.Fatal("product fixture", err)
	}
	var foreign int64
	if err := db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Foreign',100,'VND',10,'published') RETURNING id", outsider).Scan(&foreign); err != nil {
		t.Fatal(err)
	}
	create := func(owner int64, key string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,$3,100,'VND','received',false) RETURNING id", owner, seller, key).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	id := create(buyer, "batch")
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) SELECT $1,id,'Snapshot '||id,100,3 FROM market_products WHERE seller_id=$2 ORDER BY id DESC", id, seller)
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Foreign snapshot',100,3)", id, foreign)
	exec("UPDATE market_products SET status='archived' WHERE id=$1", products[0])
	exec("UPDATE market_products SET moderation_removed_at=now() WHERE id=$1", products[1])
	exec("UPDATE market_products SET stock=0 WHERE id=$1", products[2])
	exec("UPDATE market_order_items SET quantity=100 WHERE order_id=$1 AND product_id=$2", id, products[3])
	exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,20),($1,$3,8)", buyer, products[4], products[5])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	call := func(id int64, actor int) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", fmt.Sprintf("/api/marketplace/orders/%d/reorder", id), nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	wantCode := func(id int64, actor, want int) {
		t.Helper()
		w := call(id, actor)
		if w.Code != want || w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatalf("reorder actor %d HTTP%d want%d", actor, w.Code, want)
		}
	}
	unchanged := func() {
		t.Helper()
		count(2, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1", buyer)
		count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=20", buyer, products[4])
		count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=8", buyer, products[5])
		count(n-1, "SELECT count(*) FROM market_products WHERE seller_id=$1 AND stock=10", seller)
		count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=0", products[2])
		count(1, "SELECT count(*) FROM market_orders WHERE id=$1 AND status='received' AND NOT inventory_reserved", id)
	}
	wantCode(id, 1, 404)
	wantCode(id, 2, 404)
	self := create(seller, "self")
	wantCode(self, 1, 400)
	for _, pair := range [][2]int64{{buyer, seller}, {seller, buyer}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		wantCode(id, 0, 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		unchanged()
	}
	// Force a late line failure. Earlier inserts and existing quantities must roll back.
	constraint := fmt.Sprintf("fixture_reorder_%d", stamp)
	exec(fmt.Sprintf("ALTER TABLE market_cart_items ADD CONSTRAINT %s CHECK(product_id <> %d) NOT VALID", constraint, products[n-1]))
	defer db.Exec(context.Background(), "ALTER TABLE market_cart_items DROP CONSTRAINT IF EXISTS "+constraint)
	wantCode(id, 0, 503)
	unchanged()
	exec("ALTER TABLE market_cart_items DROP CONSTRAINT " + constraint)
	// A deferred fault occurs after the entire upsert succeeds, including existing
	// quantities and timestamps. A retry must not retain any partial cart update.
	exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity) VALUES($1,$2,7)", outsider, products[5])
	snapshot := func(includeCart bool) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT (jsonb_build_object(
 'carts',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY buyer_id,product_id),'[]') FROM market_cart_items c WHERE buyer_id=ANY($1::bigint[])),
 'products',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM market_products p WHERE seller_id=ANY($1::bigint[])),
 'orders',(SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM market_orders o WHERE buyer_id=ANY($1::bigint[])),
 'items',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.order_id,i.product_id),'[]') FROM market_order_items i JOIN market_orders o ON o.id=i.order_id WHERE o.buyer_id=ANY($1::bigint[])),
 'history',(SELECT COALESCE(jsonb_agg(to_jsonb(h) ORDER BY h.id),'[]') FROM market_order_history h JOIN market_orders o ON o.id=h.order_id WHERE o.buyer_id=ANY($1::bigint[])),
 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY n.id),'[]') FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE o.buyer_id=ANY($1::bigint[])))-CASE WHEN $2 THEN '' ELSE 'carts' END)::text`, ids[:], includeCart).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	before := snapshot(true)
	beforeOrder := snapshot(false)
	for _, fault := range []struct {
		event   string
		product int64
	}{
		{"INSERT", products[n-1]},
		{"UPDATE", products[5]},
	} {
		func() {
			name := fmt.Sprintf("fixture_reorder_commit_%d", stamp)
			exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture reorder commit fault'; END $$")
			defer exec("DROP FUNCTION " + name + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON market_cart_items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.buyer_id=%d AND NEW.product_id=%d) EXECUTE FUNCTION %s()", name, fault.event, buyer, fault.product, name))
			defer exec("DROP TRIGGER " + name + " ON market_cart_items")
			wantCode(id, 0, 503)
			if snapshot(true) != before {
				t.Fatalf("reorder %s commit fault changed durable rows", fault.event)
			}
			unchanged()
		}()
	}
	type line struct {
		ProductID int64  `json:"productId"`
		Title     string `json:"title"`
		Quantity  int    `json:"quantity"`
	}
	expected := map[string][]line{"added": {}, "unavailable": {}}
	for i, p := range products {
		l := line{p, fmt.Sprintf("Snapshot %d", p), 3}
		if i == 3 {
			l.Quantity = 100
		}
		if i < 5 {
			expected["unavailable"] = append(expected["unavailable"], l)
		} else {
			expected["added"] = append(expected["added"], l)
		}
	}
	encoded, err := json.Marshal(expected)
	if err != nil {
		t.Fatal(err)
	}
	out := make(chan *httptest.ResponseRecorder, 2)
	for i := 0; i < 2; i++ {
		go func() { out <- call(id, 0) }()
	}
	for i := 0; i < 2; i++ {
		w := <-out
		if w.Code != 200 || !bytes.Equal(bytes.TrimSpace(w.Body.Bytes()), encoded) {
			t.Fatalf("reorder parity HTTP%d", w.Code)
		}
	}
	if snapshot(false) != beforeOrder {
		t.Fatal("successful reorder changed order, inventory, history or notices")
	}
	count(n-4, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1", buyer)
	count(n-6, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND quantity=3", buyer)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=20", buyer, products[4])
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=8", buyer, products[5])
	count(0, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2", buyer, foreign)
	// An overlapping order with a larger quantity wins, independent of retry order.
	other := create(buyer, "overlap")
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Overlap',100,9),($1,$3,'Overlap last',100,9)", other, products[5], products[n-1])
	go func() { out <- call(id, 0) }()
	go func() { out <- call(other, 0) }()
	for i := 0; i < 2; i++ {
		if w := <-out; w.Code != 200 {
			t.Fatalf("overlap status=%d", w.Code)
		}
	}
	count(2, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=ANY($2::bigint[]) AND quantity=9", buyer, []int64{products[5], products[n-1]})
	empty := create(buyer, "empty")
	w := call(empty, 0)
	if w.Code != 200 || strings.TrimSpace(w.Body.String()) != `{"added":[],"unavailable":[]}` {
		t.Fatalf("empty reorder HTTP%d", w.Code)
	}
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Unavailable',100,1)", empty, products[0])
	w = call(empty, 0)
	if w.Code != 200 || strings.TrimSpace(w.Body.String()) != fmt.Sprintf(`{"added":[],"unavailable":[{"productId":%d,"title":"Unavailable","quantity":1}]}`, products[0]) {
		t.Fatalf("unavailable reorder HTTP%d", w.Code)
	}
	count(n-4, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1", buyer)
	count(n-1, "SELECT count(*) FROM market_products WHERE seller_id=$1 AND stock=10", seller)
	count(1, "SELECT count(*) FROM market_products WHERE id=$1 AND stock=0", products[2])
	count(1, "SELECT count(*) FROM market_orders WHERE id=$1 AND status='received' AND NOT inventory_reserved", id)
	count(0, "SELECT count(*) FROM market_order_notifications WHERE order_id=$1", id)
	count(1, "SELECT count(*) FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2 AND quantity=7", outsider, products[5])
}
