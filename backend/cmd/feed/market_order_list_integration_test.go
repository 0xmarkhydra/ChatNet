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

func TestMarketOrderListRolePaginationIntegration(t *testing.T) {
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
	cfg.MaxConns = 1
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
	const secret = "market-order-list-test"
	var ids [4]int64
	var tokens [4]string
	prefix := fmt.Sprintf("order_list_%d_", time.Now().UnixNano())
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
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
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE buyer_id=ANY($1::bigint[]) OR seller_id=ANY($1::bigint[])", ids[:])
	type expected struct {
		o             marketOrder
		buyer, seller int
	}
	var want []expected
	statuses := []string{marketOrderPending, marketOrderConfirmed, marketOrderShipping, marketOrderReceived, marketOrderCancelled}
	for i := 0; i < 150; i++ {
		buyer, seller := 0, 1
		if i%3 == 1 {
			buyer, seller = 2, 0
		}
		if i%3 == 2 {
			buyer, seller = 1, 2
		}
		// 50 orders per pair plus an extra one below for a nonempty second page.
		var o marketOrder
		o.BuyerID, o.SellerID = ids[buyer], ids[seller]
		o.AmountTotal = int64(i+1) * 100
		o.PriceUnit = "VND"
		if i%2 == 0 {
			o.PriceUnit = "USD"
		}
		o.Status = statuses[i%len(statuses)]
		o.InventoryReserved = i%2 == 0
		if i%4 == 0 {
			o.TrackingCode = fmt.Sprintf("FIXTURE-%d", i)
		}
		if err = db.QueryRow(ctx, `INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,tracking_code,inventory_reserved)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id,created_at::text`, o.BuyerID, o.SellerID, fmt.Sprintf("%s%d", prefix, i), o.AmountTotal, o.PriceUnit, o.Status, o.TrackingCode, o.InventoryReserved).Scan(&o.ID, &o.CreatedAt); err != nil {
			t.Fatal(err)
		}
		want = append(want, expected{o, buyer, seller})
	}
	for i, c := range [][2]int{{0, 1}, {2, 0}} {
		o := marketOrder{BuyerID: ids[c[0]], SellerID: ids[c[1]], AmountTotal: 200, PriceUnit: "VND", Status: marketOrderPending, InventoryReserved: true}
		if err = db.QueryRow(ctx, `INSERT INTO market_orders(buyer_id,seller_id,idempotency_key,amount_total,price_unit,status,inventory_reserved)
 VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id,created_at::text`, o.BuyerID, o.SellerID, fmt.Sprintf("%sextra-%d", prefix, i), o.AmountTotal, o.PriceUnit, o.Status, o.InventoryReserved).Scan(&o.ID, &o.CreatedAt); err != nil {
			t.Fatal(err)
		}
		want = append(want, expected{o, c[0], c[1]})
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	get := func(actor int, path string, wantStatus int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest("GET", path, nil).WithContext(ctx)
		if actor >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != wantStatus {
			t.Fatalf("actor=%d path=%s status=%d want=%d", actor, path, w.Code, wantStatus)
		}
		if wantStatus == 200 && w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("private cache header missing")
		}
		return w
	}
	for _, mode := range []string{"force_custom_plan", "force_generic_plan"} {
		exec("SET plan_cache_mode=" + mode)
		for _, actor := range []int{0, 1, 2, 3} {
			for _, seller := range []bool{false, true} {
				path := "/api/marketplace/orders"
				if seller {
					path += "/seller"
				}
				var expectedOrders []marketOrder
				for i := len(want) - 1; i >= 0; i-- {
					v := want[i]
					if (!seller && v.buyer == actor) || (seller && v.seller == actor) {
						expectedOrders = append(expectedOrders, v.o)
					}
				}
				before := int64(9223372036854775807)
				for off := 0; ; {
					w := get(actor, fmt.Sprintf("%s?limit=50&before=%d", path, before), 200)
					var got struct {
						Orders []marketOrder `json:"orders"`
					}
					if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || got.Orders == nil {
						t.Fatal("invalid orders response")
					}
					n := min(50, len(expectedOrders)-off)
					if len(got.Orders) != n {
						t.Fatalf("%s actor%d seller%t len=%d want=%d", mode, actor, seller, len(got.Orders), n)
					}
					if n == 0 {
						break
					}
					for i, v := range got.Orders {
						if v != expectedOrders[off+i] {
							t.Fatalf("%s actor%d seller%t order projection or scope changed at %d", mode, actor, seller, i)
						}
					}
					off += n
					before = got.Orders[n-1].ID
				}
			}
		}
	}
	for _, path := range []string{"/api/marketplace/orders", "/api/marketplace/orders/seller"} {
		get(-1, path, 401)
		for _, query := range []string{"limit=0", "limit=51", "limit=bad", "before=0", "before=-1", "before=9223372036854775808", "before=bad"} {
			get(0, path+"?"+query, 400)
		}
	}
}
