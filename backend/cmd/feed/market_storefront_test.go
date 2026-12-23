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

func TestMarketStorefrontIntegration(t *testing.T) {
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
	const secret = "market-store-fixture"
	var ids [3]int64
	var names, tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("ms_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", ids[0])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	raw := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		return w
	}
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		w := raw(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%d %s %s = %d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	const base = "/api/marketplace"
	seller := fmt.Sprintf("%s/sellers/%d", base, ids[0])
	check := func(viewer, active, sold, reviews int, avg float64) {
		t.Helper()
		var v struct {
			ActiveCount   int
			SoldCount     int
			ReviewCount   int
			AverageRating *float64
			Introduction  string
		}
		body := req(viewer, "GET", seller, "", 200)
		if json.Unmarshal([]byte(body), &v) != nil || v.ActiveCount != active || v.SoldCount != sold || v.ReviewCount != reviews || v.Introduction != "Fixture shop" {
			t.Fatal(body)
		}
		if reviews == 0 && v.AverageRating != nil || reviews > 0 && (v.AverageRating == nil || *v.AverageRating != avg) {
			t.Fatal("rating incorrect", body)
		}
		if strings.Contains(body, "verified") || strings.Contains(body, "responseTime") {
			t.Fatal("fake metric", body)
		}
	}
	req(0, "PUT", base+"/sellers/me/introduction", `{"introduction":"Fixture shop"}`, 200)
	req(1, "PUT", base+"/sellers/me/introduction", `{"introduction":"Other shop"}`, 200)
	check(1, 0, 0, 0, 0)
	var product, archived int64
	if e = db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Fixture product',100,'VND',10,'published') RETURNING id", ids[0]).Scan(&product); e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Archived item',100,'VND',10,'archived') RETURNING id", ids[0]).Scan(&archived); e != nil {
		t.Fatal(e)
	}
	createOrder := func(buyer int64, status, key string) int64 {
		t.Helper()
		var id int64
		if e := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,$3,300,'VND',$4,true) RETURNING id", buyer, ids[0], key, status).Scan(&id); e != nil {
			t.Fatal(e)
		}
		return id
	}
	order := createOrder(ids[1], marketOrderPending, names[1]+"-1")
	exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Fixture product',100,2),($1,$3,'Archived item',100,1)", order, product, archived)
	review := fmt.Sprintf("%s/orders/%d/review", base, order)
	reorder := fmt.Sprintf("%s/orders/%d/reorder", base, order)
	req(1, "POST", review, `{"rating":5,"comment":"Good"}`, 409)
	req(2, "POST", review, `{"rating":5}`, 404)
	req(0, "POST", review, `{"rating":5}`, 404)
	exec("UPDATE market_orders SET status='received' WHERE id=$1", order)
	check(1, 1, 3, 0, 0)
	req(1, "POST", review, `{"rating":6}`, 400)
	results := make(chan int, 2)
	for i := 0; i < 2; i++ {
		go func() { results <- raw(1, "POST", review, `{"rating":5,"comment":"Good"}`).Code }()
	}
	a, b := <-results, <-results
	if !(a == 201 && b == 409 || a == 409 && b == 201) {
		t.Fatalf("concurrent reviews %d,%d", a, b)
	}
	check(2, 1, 3, 1, 5)
	req(1, "PATCH", review, `{"rating":4,"comment":"Updated"}`, 200)
	check(2, 1, 3, 1, 4)
	exec("UPDATE market_order_reviews SET created_at=NOW()-INTERVAL '8 days' WHERE order_id=$1", order)
	req(1, "PATCH", review, `{"rating":3}`, 409)
	self := createOrder(ids[0], marketOrderReceived, names[0]+"-self")
	req(0, "POST", fmt.Sprintf("%s/orders/%d/review", base, self), `{"rating":5}`, 400)
	for _, pair := range [][2]int64{{ids[2], ids[1]}, {ids[1], ids[2]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		check(2, 1, 3, 0, 0)
		if strings.Contains(req(2, "GET", seller+"/reviews", "", 200), "Updated") {
			t.Fatal("review leaked")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	for _, pair := range [][2]int64{{ids[1], ids[0]}, {ids[0], ids[1]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		req(1, "GET", seller, "", 404)
		req(1, "GET", seller+"/reviews", "", 404)
		req(1, "GET", seller+"/products", "", 404)
		req(1, "PATCH", review, `{"rating":3}`, 404)
		req(1, "POST", reorder, "", 404)
		check(2, 1, 3, 0, 0)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	req(2, "POST", reorder, "", 404)
	for i := 0; i < 2; i++ {
		var v struct {
			Added, Unavailable []struct {
				ProductID int64
				Quantity  int
			}
		}
		body := req(1, "POST", reorder, "", 200)
		if json.Unmarshal([]byte(body), &v) != nil || len(v.Added) != 1 || v.Added[0].ProductID != product || v.Added[0].Quantity != 2 || len(v.Unavailable) != 1 || v.Unavailable[0].ProductID != archived {
			t.Fatal(body)
		}
	}
	var qty int
	if e = db.QueryRow(ctx, "SELECT quantity FROM market_cart_items WHERE buyer_id=$1 AND product_id=$2", ids[1], product).Scan(&qty); e != nil || qty != 2 {
		t.Fatal("reorder duplicate", qty, e)
	}
	second := createOrder(ids[2], marketOrderReceived, names[2]+"-2")
	req(2, "POST", fmt.Sprintf("%s/orders/%d/review", base, second), `{"rating":2}`, 201)
	check(0, 1, 3, 2, 3)
	var page struct {
		Reviews    []marketReview
		NextBefore *int64
	}
	body := req(0, "GET", seller+"/reviews?limit=1", "", 200)
	if json.Unmarshal([]byte(body), &page) != nil || len(page.Reviews) != 1 || page.Reviews[0].OrderID != second || page.NextBefore == nil {
		t.Fatal(body)
	}
	body = req(0, "GET", seller+fmt.Sprintf("/reviews?limit=1&before=%d", *page.NextBefore), "", 200)
	if json.Unmarshal([]byte(body), &page) != nil || len(page.Reviews) != 1 || page.Reviews[0].OrderID != order || page.NextBefore != nil {
		t.Fatal(body)
	}
	if body := req(1, "GET", seller+"/products", "", 200); !strings.Contains(body, "Fixture product") || strings.Contains(body, "Archived item") {
		t.Fatal(body)
	}
}
