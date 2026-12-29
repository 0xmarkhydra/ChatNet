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
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	var sessionKeys []string
	defer func() {
		if len(sessionKeys) == 0 {
			return
		}
		cleanup, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := rdb.Del(cleanup, sessionKeys...).Err(); err != nil {
			t.Error("clean owned fixture sessions", err)
		}
	}()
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
		keys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
		if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
			t.Fatalf("fixture session key collision %d: %v", n, err)
		}
		sessionKeys = append(sessionKeys, keys...)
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
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'introductions',(SELECT jsonb_agg(jsonb_build_array(id,market_introduction) ORDER BY id) FROM users WHERE id=ANY($1::bigint[])),
 'products',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM market_products p WHERE seller_id=$2),
 'orders',(SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM market_orders o WHERE seller_id=$2),
 'items',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.order_id,i.product_id),'[]') FROM market_order_items i JOIN market_orders o ON o.id=i.order_id WHERE o.seller_id=$2),
 'reviews',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY v.order_id),'[]') FROM market_order_reviews v JOIN market_orders o ON o.id=v.order_id WHERE o.seller_id=$2),
 'history',(SELECT COALESCE(jsonb_agg(to_jsonb(h) ORDER BY h.id),'[]') FROM market_order_history h JOIN market_orders o ON o.id=h.order_id WHERE o.seller_id=$2),
 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY n.id),'[]') FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE o.seller_id=$2))::text`, ids[:], ids[0]).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(table, event, predicate string, actor int, method, path, body string) {
		t.Helper()
		before := snapshot()
		name := fmt.Sprintf("fixture_store_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture store commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, event, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		req(actor, method, path, body, 503)
		if snapshot() != before {
			t.Fatalf("failed %s %s changed durable marketplace rows", method, path)
		}
	}
	introduction := base + "/sellers/me/introduction"
	beforeIntroduction := snapshot()
	failCommit("users", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.market_introduction='Updated shop'", ids[0]), 0, "PUT", introduction, `{"introduction":"Updated shop"}`)
	check(1, 0, 0, 0, 0)
	req(0, "PUT", introduction, `{"introduction":"Updated shop"}`, 200)
	if body := req(2, "GET", seller, "", 200); !strings.Contains(body, "Updated shop") {
		t.Fatal("successful introduction retry not visible")
	}
	req(0, "PUT", introduction, `{"introduction":"Fixture shop"}`, 200)
	if snapshot() != beforeIntroduction {
		t.Fatal("unrelated introduction changed")
	}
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
	failCommit("market_order_reviews", "INSERT", fmt.Sprintf("NEW.order_id=%d", order), 1, "POST", review, `{"rating":5,"comment":"Good"}`)
	check(2, 1, 3, 0, 0)
	if body := req(2, "GET", seller+"/reviews", "", 200); strings.Contains(body, "Good") {
		t.Fatal("failed review became visible")
	}
	results := make(chan int, 2)
	for i := 0; i < 2; i++ {
		go func() { results <- raw(1, "POST", review, `{"rating":5,"comment":"Good"}`).Code }()
	}
	a, b := <-results, <-results
	if !(a == 201 && b == 409 || a == 409 && b == 201) {
		t.Fatalf("concurrent reviews %d,%d", a, b)
	}
	check(2, 1, 3, 1, 5)
	beforeReview := req(2, "GET", seller+"/reviews", "", 200)
	failCommit("market_order_reviews", "UPDATE", fmt.Sprintf("NEW.order_id=%d", order), 1, "PATCH", review, `{"rating":4,"comment":"Updated"}`)
	check(2, 1, 3, 1, 5)
	if req(2, "GET", seller+"/reviews", "", 200) != beforeReview {
		t.Fatal("failed edit changed published review")
	}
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
	t.Run("review_edit_window_and_unicode_retention", func(t *testing.T) {
		path := fmt.Sprintf("%s/orders/%d/review", base, second)
		exec("UPDATE market_order_reviews SET created_at=NOW()-INTERVAL '7 days'+INTERVAL '5 minutes',updated_at=NOW()-INTERVAL '7 days'+INTERVAL '5 minutes' WHERE order_id=$1", second)
		encode := func(rating int, comment string) string {
			t.Helper()
			buf, err := json.Marshal(map[string]any{"rating": rating, "comment": comment})
			if err != nil {
				t.Fatal(err)
			}
			return string(buf)
		}
		nonReviews := func() string {
			t.Helper()
			var rows map[string]json.RawMessage
			if err := json.Unmarshal([]byte(snapshot()), &rows); err != nil {
				t.Fatal(err)
			}
			delete(rows, "reviews")
			result, err := json.Marshal(rows)
			if err != nil {
				t.Fatal(err)
			}
			return string(result)
		}
		initial := nonReviews()
		var created string
		if err := db.QueryRow(ctx, "SELECT created_at::text FROM market_order_reviews WHERE order_id=$1", second).Scan(&created); err != nil {
			t.Fatal(err)
		}
		comment := strings.Repeat("旅🌍", 500)
		var edited marketReview
		if err := json.Unmarshal([]byte(req(2, "PATCH", path, encode(5, "  "+comment+"  "), 200)), &edited); err != nil || edited.Rating != 5 || edited.Comment != comment || edited.CreatedAt != created || edited.OrderID != second || edited.ReviewerID != ids[2] || edited.UpdatedAt == created {
			t.Fatal("inside edit window: incorrect review metadata", err)
		}
		verify := func(want marketReview, avg float64) {
			t.Helper()
			for _, actor := range []int{0, 1, 2} {
				check(actor, 1, 3, 2, avg)
				var result struct{ Reviews []marketReview }
				if err := json.Unmarshal([]byte(req(actor, "GET", seller+"/reviews?limit=50", "", 200)), &result); err != nil || len(result.Reviews) != 2 || result.Reviews[0] != want || result.Reviews[1].OrderID != order || result.Reviews[1].Rating != 4 || result.Reviews[1].Comment != "Updated" {
					t.Fatalf("actor %d review page mismatch %v", actor, err)
				}
			}
			if nonReviews() != initial {
				t.Fatal("review edit changed unrelated marketplace data")
			}
		}
		verify(edited, 4.5)
		before := snapshot()
		for _, invalid := range []string{encode(0, ""), encode(6, ""), encode(5, comment+"X")} {
			req(2, "PATCH", path, invalid, 400)
			if snapshot() != before {
				t.Fatal("invalid review modified stored data")
			}
		}
		if err := json.Unmarshal([]byte(req(2, "PATCH", path, encode(1, "   "), 200)), &edited); err != nil || edited.Rating != 1 || edited.Comment != "" || edited.CreatedAt != created {
			t.Fatal("empty comment edit did not preserve creation time", err)
		}
		verify(edited, 2.5)
		// Advance only this synthetic review beyond the window, without sleeping.
		exec("UPDATE market_order_reviews SET created_at=NOW()-INTERVAL '7 days'-INTERVAL '5 minutes' WHERE order_id=$1", second)
		if err := db.QueryRow(ctx, "SELECT created_at::text FROM market_order_reviews WHERE order_id=$1", second).Scan(&edited.CreatedAt); err != nil {
			t.Fatal(err)
		}
		before = snapshot()
		req(2, "PATCH", path, encode(4, "Too late"), 409)
		verify(edited, 2.5)
		if snapshot() != before {
			t.Fatal("expired review update changed durable data")
		}
	})
}
