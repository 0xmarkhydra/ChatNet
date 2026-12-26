package main

import (
	"bytes"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestMarketCartPageVisibilityIntegration(t *testing.T) {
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
	const secret = "market-cart-page-fixture"
	var ids [6]int64
	var names, tokens [6]string
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("cart_page_%d_%d", stamp, i)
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
	buyer, sparse := ids[0], ids[1]
	first := mediax.Attachment{Name: "Ảnh <&>.png", SizeBytes: 10, ContentType: "image/png", Kind: "image"}
	stored := first
	stored.StorageRef = "private-cart-fixture"
	stored.URL = "https://example.invalid/private-cart"
	raw, err := json.Marshal([]mediax.Attachment{stored, {StorageRef: "private-second", Name: "Second", Kind: "image"}})
	if err != nil {
		t.Fatal(err)
	}
	type entry struct {
		line    marketCartLine
		removed bool
		seller  int
	}
	var entries []entry
	const n = 600
	for i := 0; i < n; i++ {
		seller := 3 + i%3
		status := "published"
		if i%7 == 0 {
			status = "archived"
		}
		if i%11 == 0 {
			status = "draft"
		}
		removed := i%13 == 0
		im := []mediax.Attachment{}
		imageJSON := []byte("[]")
		if i%5 == 0 {
			im = []mediax.Attachment{first}
			imageJSON = raw
		}
		p := marketProduct{SellerID: ids[seller], Title: fmt.Sprintf("Sản phẩm %d 日本", i), Description: "Mô tả", PriceAmount: 9007199254740993 + int64(i), PriceUnit: "VND", Stock: i % 10, Status: status, Category: "other", Condition: "unspecified", Images: im, SellerUsername: names[seller], SellerName: names[seller]}
		if err := db.QueryRow(ctx, `INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status,images,moderation_removed_at,created_at)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8::jsonb,CASE WHEN $9::bool THEN now() ELSE NULL END,'2021-05-02T12:34:56.123456Z') RETURNING id,created_at::text`, p.SellerID, p.Title, p.Description, p.PriceAmount, p.PriceUnit, p.Stock, status, string(imageJSON), removed).Scan(&p.ID, &p.CreatedAt); err != nil {
			t.Fatal(err)
		}
		qty := 1 + i%9
		exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity,updated_at) VALUES($1,$2,$3,'2021-05-01T00:00:00Z'::timestamptz+$4::int*interval '1 microsecond')", buyer, p.ID, qty, i)
		entries = append(entries, entry{marketCartLine{marketProduct: p, Quantity: qty}, removed, seller})
	}
	// Sparse buyer has a separate ordered cart, no other buyer data.
	for _, i := range []int{1, 2, 3} {
		exec("INSERT INTO market_cart_items(buyer_id,product_id,quantity,updated_at) VALUES($1,$2,9,'2021-05-02T00:00:00Z'::timestamptz+$3::int*interval '1 microsecond')", sparse, entries[i].line.ID, i)
	}
	app := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	app.mountMarketplace(mux)
	call := func(actor int) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", "/api/marketplace/cart", nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	compare := func(actor int, items []marketCartLine) {
		t.Helper()
		if items == nil {
			items = []marketCartLine{}
		}
		want, e := json.Marshal(map[string]any{"items": items})
		if e != nil {
			t.Fatal(e)
		}
		w := call(actor)
		if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" || !bytes.Equal(bytes.TrimSpace(w.Body.Bytes()), want) {
			t.Fatalf("cart mismatch actor=%d HTTP%d length=%d want=%d", actor, w.Code, w.Body.Len(), len(want))
		}
		if strings.Contains(w.Body.String(), "private-cart-fixture") || strings.Contains(w.Body.String(), "private-second") || strings.Contains(w.Body.String(), "example.invalid/private-cart") {
			t.Fatal("raw storage data leaked")
		}
	}
	blocked := map[int]bool{}
	checkDense := func() {
		t.Helper()
		want := []marketCartLine{}
		for i := n - 1; i >= 0 && len(want) < 200; i-- {
			x := entries[i]
			if !x.removed && !blocked[x.seller] {
				want = append(want, x.line)
			}
		}
		compare(0, want)
	}
	checkDense()
	small := []marketCartLine{}
	for _, i := range []int{3, 2, 1} {
		x := entries[i].line
		x.Quantity = 9
		small = append(small, x)
	}
	compare(1, small)
	compare(2, nil)
	// The newest 420 rows are moderated. A bounded head must fall back to the
	// older eligible rows, not truncate a page on moderation.
	var oldRemoved []bool
	var topIDs []int64
	for i := 180; i < n; i++ {
		oldRemoved = append(oldRemoved, entries[i].removed)
		entries[i].removed = true
		topIDs = append(topIDs, entries[i].line.ID)
	}
	exec("UPDATE market_products SET moderation_removed_at=now() WHERE id=ANY($1::bigint[])", topIDs)
	checkDense()
	exec("UPDATE market_products SET moderation_removed_at=NULL WHERE id=ANY($1::bigint[])", topIDs)
	var originallyRemoved []int64
	for i, v := range oldRemoved {
		entries[180+i].removed = v
		if v {
			originallyRemoved = append(originallyRemoved, entries[180+i].line.ID)
		}
	}
	exec("UPDATE market_products SET moderation_removed_at=now() WHERE id=ANY($1::bigint[])", originallyRemoved)
	checkDense()
	// Reciprocal blocks are cart-specific, including the reverse direction.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", buyer, ids[3], ids[4])
	blocked[3] = true
	blocked[4] = true
	checkDense()
	compare(1, small)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", buyer, ids[5])
	blocked[5] = true
	checkDense()
}
