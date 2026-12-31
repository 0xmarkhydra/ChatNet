package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketStoreProductsPageVisibilityIntegration(t *testing.T) {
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
	const secret = "store-products-page-fixture"
	var ids [4]int64
	var names, tokens [4]string
	stamp := time.Now().UnixNano()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("store_products_page_%d_%d", stamp, i)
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
	exec("UPDATE users SET avatar_ref='private-avatar-fixture' WHERE id=$1", seller)
	avatarURL := strings.TrimRight(config.Env("MEDIA_PUBLIC_ORIGIN", "https://api-chat.codelocal.cloud"), "/") + "/api/users/" + url.PathEscape(names[0]) + "/avatar"
	// The stored URL and raw ref must never appear, and only the first image
	// may be returned by the storefront page.
	fixtureImages := []mediax.Attachment{{StorageRef: "private-image-fixture", Name: "Ảnh <&>.png", SizeBytes: 123, ContentType: "image/png", Kind: "image", URL: "https://example.invalid/private-image"}, {StorageRef: "private-second-fixture", Name: "Second image", SizeBytes: 456, ContentType: "image/png", Kind: "image"}}
	encodedImages, err := json.Marshal(fixtureImages)
	if err != nil {
		t.Fatal(err)
	}
	first := fixtureImages[0]
	first.StorageRef = ""
	first.URL = ""
	var eligible []marketProduct
	for i := 0; i < 80; i++ {
		status := "published"
		if i%7 == 0 {
			status = "archived"
		}
		if i%11 == 0 {
			status = "draft"
		}
		removed := i%13 == 0
		images := []mediax.Attachment{}
		raw := []byte("[]")
		if i%3 == 0 {
			images = []mediax.Attachment{first}
			raw = encodedImages
		}
		p := marketProduct{SellerID: seller, Title: fmt.Sprintf("Sản phẩm 日本 <&> %d", i), Description: "Mô tả & kiểm", PriceAmount: 9007199254740993 + int64(i), PriceUnit: "VND", Stock: i % 8, Status: status, Category: "other", Condition: "unspecified", City: "Hà Nội", District: "Tây Hồ", Images: images, SellerUsername: names[0], SellerName: names[0], SellerAvatarURL: avatarURL}
		if err := db.QueryRow(ctx, `INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status,category,item_condition,city,district,images,moderation_removed_at,created_at)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12::jsonb,CASE WHEN $13::bool THEN now() ELSE NULL END,'2021-05-02T12:34:56.123456Z') RETURNING id,created_at::text`, seller, p.Title, p.Description, p.PriceAmount, p.PriceUnit, p.Stock, status, p.Category, p.Condition, p.City, p.District, string(raw), removed).Scan(&p.ID, &p.CreatedAt); err != nil {
			t.Fatal(err)
		}
		if status == "published" && !removed {
			eligible = append(eligible, p)
		}
	}
	exec("INSERT INTO market_products(seller_id,title,price_amount,price_unit,stock,status) VALUES($1,'Private unrelated product',100,'USD',10,'published')", ids[3])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	call := func(id int64, actor int, query string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", fmt.Sprintf("/api/marketplace/sellers/%d/products%s", id, query), nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	type response struct {
		NextBefore *int64          `json:"nextBefore"`
		Products   []marketProduct `json:"products"`
	}
	check := func(actor, limit int, before int64, withAvatar bool) *int64 {
		t.Helper()
		want := response{Products: []marketProduct{}}
		for i := len(eligible) - 1; i >= 0; i-- {
			p := eligible[i]
			if p.ID >= before {
				continue
			}
			if !withAvatar {
				p.SellerAvatarURL = ""
			}
			want.Products = append(want.Products, p)
			if len(want.Products) > limit {
				want.Products = want.Products[:limit]
				want.NextBefore = &want.Products[len(want.Products)-1].ID
				break
			}
		}
		encoded, err := json.Marshal(want)
		if err != nil {
			t.Fatal(err)
		}
		w := call(seller, actor, fmt.Sprintf("?limit=%d&before=%d", limit, before))
		if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" || !bytes.Equal(bytes.TrimSpace(w.Body.Bytes()), encoded) {
			t.Fatalf("product page mismatch actor %d limit %d HTTP%d, body length %d want %d", actor, limit, w.Code, w.Body.Len(), len(encoded))
		}
		if strings.Contains(w.Body.String(), "private-image-fixture") || strings.Contains(w.Body.String(), "private-avatar-fixture") || strings.Contains(w.Body.String(), "example.invalid/private-image") {
			t.Fatal("raw media disclosed")
		}
		return want.NextBefore
	}
	for _, actor := range []int{0, 1, 3} {
		for _, limit := range []int{1, 10, 50} {
			before := int64(math.MaxInt64)
			for i := 0; i < 100; i++ {
				n := check(actor, limit, before, true)
				if n == nil {
					break
				}
				if *n >= before {
					t.Fatal("cursor did not advance")
				}
				before = *n
				if i == 99 {
					t.Fatal("pagination never ended")
				}
			}
		}
		check(actor, 50, eligible[8].ID, true)
	}
	empty := call(ids[2], 1, "?limit=50")
	if empty.Code != 200 || strings.TrimSpace(empty.Body.String()) != `{"nextBefore":null,"products":[]}` {
		t.Fatalf("empty page HTTP%d", empty.Code)
	}
	for _, x := range []struct {
		id    int64
		query string
		code  int
	}{{seller, "?limit=0", 400}, {seller, "?limit=51", 400}, {seller, "?before=0", 400}, {seller, "?before=bad", 400}, {0, "", 400}, {math.MaxInt64, "", 404}} {
		if w := call(x.id, 1, x.query); w.Code != x.code {
			t.Fatalf("invalid page status %d want %d", w.Code, x.code)
		}
	}
	for _, pair := range [][2]int64{{viewer, seller}, {seller, viewer}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		w := call(seller, 1, "")
		if w.Code != 404 || strings.Contains(w.Body.String(), "Sản phẩm") {
			t.Fatal("blocked store disclosed products")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		check(1, 50, math.MaxInt64, true)
	}
	exec("UPDATE users SET avatar_ref=NULL WHERE id=$1", seller)
	check(1, 50, math.MaxInt64, false)
}
