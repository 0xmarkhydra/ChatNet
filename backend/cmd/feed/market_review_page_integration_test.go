package main

import (
	"bytes"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestMarketReviewPageVisibilityIntegration(t *testing.T) {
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
	const secret = "market-review-page-fixture"
	var ids [9]int64
	var tokens, names [9]string
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("review_page_%d_%d", stamp, i)
		names[i] = name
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
	seller, viewer := ids[0], ids[1]
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", seller)
	type entry struct {
		review marketReview
		buyer  int
		status string
	}
	var entries []entry
	create := func(buyer int, status string, reviewed bool) {
		t.Helper()
		var id int64
		key := fmt.Sprintf("review-fixture-%d", len(entries))
		if err := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,$3,100,'VND',$4,false) RETURNING id", ids[buyer], seller, key, status).Scan(&id); err != nil {
			t.Fatal(err)
		}
		v := marketReview{OrderID: id, ReviewerID: ids[buyer], ReviewerUsername: names[buyer], ReviewerName: names[buyer], Rating: 1 + int(id%5), Comment: fmt.Sprintf("Đánh giá 日本 <&> %d", id)}
		if reviewed {
			if err := db.QueryRow(ctx, "INSERT INTO market_order_reviews(order_id,rating,comment,created_at,updated_at) VALUES($1,$2,$3,'2021-05-02T12:34:56.123456Z','2021-05-01T01:23:45.654321Z') RETURNING created_at::text,updated_at::text", id, v.Rating, v.Comment).Scan(&v.CreatedAt, &v.UpdatedAt); err != nil {
				t.Fatal(err)
			}
		} else {
			v.Rating = 0
		}
		entries = append(entries, entry{v, buyer, status})
	}
	// Alternating buyers and old non-received or unreviewed orders.
	for i := 0; i < 120; i++ {
		status := "received"
		if i%13 == 0 {
			status = "cancelled"
		}
		if i%17 == 0 {
			status = "pending_confirmation"
		}
		create(2+i%6, status, i%11 != 0)
	}
	// Long denied suffix; filtering must happen before pagination.
	for i := 0; i < 80; i++ {
		create(2, "received", true)
	}
	for _, pair := range [][2]int64{{viewer, ids[2]}, {ids[3], viewer}, {seller, ids[4]}, {ids[5], seller}, {viewer, ids[4]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	call := func(id int64, actor int, query string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", fmt.Sprintf("/api/marketplace/sellers/%d/reviews%s", id, query), nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	type response struct {
		NextBefore *int64         `json:"nextBefore"`
		Reviews    []marketReview `json:"reviews"`
	}
	check := func(actor, limit int, before int64, allHidden bool) *int64 {
		t.Helper()
		want := response{Reviews: []marketReview{}}
		for i := len(entries) - 1; i >= 0; i-- {
			x := entries[i]
			if x.review.OrderID >= before || x.status != "received" || x.review.Rating == 0 || x.buyer == 4 || x.buyer == 5 || actor == 1 && (x.buyer == 2 || x.buyer == 3 || allHidden) {
				continue
			}
			want.Reviews = append(want.Reviews, x.review)
			if len(want.Reviews) > limit {
				want.Reviews = want.Reviews[:limit]
				want.NextBefore = &want.Reviews[len(want.Reviews)-1].OrderID
				break
			}
		}
		encoded, err := json.Marshal(want)
		if err != nil {
			t.Fatal(err)
		}
		w := call(seller, actor, fmt.Sprintf("?limit=%d&before=%d", limit, before))
		if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" || !bytes.Equal(bytes.TrimSpace(w.Body.Bytes()), encoded) {
			t.Fatalf("page mismatch actor %d limit %d before %d HTTP%d body len %d want %d", actor, limit, before, w.Code, w.Body.Len(), len(encoded))
		}
		return want.NextBefore
	}
	// Default, deep, and full walks at different limits, with independent expected order.
	for _, actor := range []int{0, 1, 8} {
		for _, limit := range []int{1, 10, 50} {
			before := int64(math.MaxInt64)
			for page := 0; page < 250; page++ {
				next := check(actor, limit, before, false)
				if next == nil {
					break
				}
				if *next >= before {
					t.Fatal("cursor did not advance")
				}
				before = *next
				if page == 249 {
					t.Fatal("pagination failed to terminate")
				}
			}
		}
		check(actor, 50, entries[10].review.OrderID, false)
	}
	empty := call(ids[8], 1, "?limit=50")
	if empty.Code != 200 || strings.TrimSpace(empty.Body.String()) != `{"nextBefore":null,"reviews":[]}` {
		t.Fatalf("empty page HTTP%d", empty.Code)
	}
	for _, x := range []struct {
		id    int64
		query string
		code  int
	}{{seller, "?limit=0", 400}, {seller, "?limit=51", 400}, {seller, "?before=0", 400}, {seller, "?before=bad", 400}, {0, "", 400}, {math.MaxInt64, "", 404}} {
		w := call(x.id, 1, x.query)
		if w.Code != x.code {
			t.Fatalf("invalid page status %d want %d", w.Code, x.code)
		}
	}
	for _, pair := range [][2]int64{{viewer, seller}, {seller, viewer}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		w := call(seller, 1, "")
		if w.Code != 404 || strings.Contains(w.Body.String(), "Đánh giá") {
			t.Fatal("blocked seller disclosed")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($1,$3)", viewer, ids[6], ids[7])
	if check(1, 50, math.MaxInt64, true) != nil {
		t.Fatal("all-hidden page has cursor")
	}
}
