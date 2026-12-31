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

func TestMarketStorefrontAggregateVisibilityIntegration(t *testing.T) {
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
	const secret = "store-aggregate-fixture"
	var ids [9]int64
	var tokens [9]string
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("store_agg_%d_%d", stamp, i)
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
	exec("UPDATE users SET market_introduction='Fixture storefront' WHERE id=$1", seller)
	var active, other int64
	if err := db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Active',100,'VND',10,'published') RETURNING id", seller).Scan(&active); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, "INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Archived',100,'VND',10,'archived') RETURNING id", seller).Scan(&other); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status,moderation_removed_at) VALUES($1,'Moderated',100,'VND',10,'published',now())", seller)
	create := func(buyer int64, key, status string, quantity, rating int) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved) VALUES($1,$2,$3,100,'VND',$4,false) RETURNING id", buyer, seller, key, status).Scan(&id); err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Snapshot',100,$3)", id, active, quantity)
		if rating > 0 {
			exec("INSERT INTO market_order_reviews(order_id,rating,comment) VALUES($1,$2,'Private fixture review')", id, rating)
		}
		return id
	}
	// Multiple item lines must not duplicate a review in avg or count, and
	// unreviewed received orders still contribute to sold count.
	for i, rating := range []int{1, 2, 3, 4, 5, 5} {
		id := create(ids[i+2], fmt.Sprintf("review-%d", i), "received", i+1, rating)
		if i == 0 {
			exec("INSERT INTO market_order_items(order_id,product_id,title,unit_price,quantity) VALUES($1,$2,'Archived snapshot',100,2)", id, other)
		}
	}
	create(ids[7], "no-review", "received", 7, 0)
	create(ids[6], "legacy-cancelled", "cancelled", 99, 1)
	create(ids[7], "legacy-pending", "pending_confirmation", 99, 1)
	// All four directions, including an overlapping blocked reviewer.
	for _, pair := range [][2]int64{{viewer, ids[2]}, {ids[3], viewer}, {seller, ids[4]}, {ids[5], seller}, {viewer, ids[4]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	call := func(id int64, actor int) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", fmt.Sprintf("/api/marketplace/sellers/%d", id), nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	check := func(id int64, actor, active, sold, count int, avg *float64) {
		t.Helper()
		w := call(id, actor)
		var got struct {
			ID                                  int64
			ActiveCount, SoldCount, ReviewCount int
			AverageRating                       *float64
			Introduction                        string
		}
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" || got.ID != id || got.ActiveCount != active || got.SoldCount != sold || got.ReviewCount != count {
			t.Fatalf("store metadata actor %d status %d mismatch", actor, w.Code)
		}
		if avg == nil {
			if got.AverageRating != nil || strings.Contains(w.Body.String(), "averageRating") {
				t.Fatal("empty rating must be omitted")
			}
		} else if got.AverageRating == nil || *got.AverageRating != *avg {
			t.Fatal("incorrect visible review average")
		}
		if strings.Contains(w.Body.String(), "Private fixture review") {
			t.Fatal("review text leaked")
		}
	}
	five, threeQuarter := 5.0, 3.25
	check(seller, 1, 1, 30, 2, &five)
	check(seller, 0, 1, 30, 4, &threeQuarter)
	check(seller, 8, 1, 30, 4, &threeQuarter)
	check(ids[8], 1, 0, 0, 0, nil)
	for _, pair := range [][2]int64{{viewer, seller}, {seller, viewer}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		w := call(seller, 1)
		if w.Code != 404 || strings.Contains(w.Body.String(), "Fixture storefront") {
			t.Fatal("blocked seller disclosed")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		check(seller, 1, 1, 30, 2, &five)
	}
	// No review remains for viewer while sales remain unchanged.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($1,$3)", viewer, ids[6], ids[7])
	check(seller, 1, 1, 30, 0, nil)
}
