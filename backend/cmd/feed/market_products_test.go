package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketProductsIntegration(t *testing.T) {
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
	const secret = "market-products-fixture"
	var ids [3]int64
	var tokens, names [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("mp_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		// Remove only this fixture's cached session after its requests finish.
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid)
		defer func() {
			if err := rdb.Del(context.Background(), active).Err(); err != nil {
				t.Error(err)
			}
		}()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	defer db.Exec(context.Background(), "DELETE FROM market_orders WHERE seller_id=$1", ids[0])
	exec("UPDATE users SET avatar_ref='fixture-avatar' WHERE id=$1", ids[0])
	var heads atomic.Int64
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodHead || !strings.Contains(r.URL.Path, fmt.Sprintf("/feed/%d/", ids[0])) {
			t.Error("unexpected fake storage call")
			w.WriteHeader(400)
			return
		}
		heads.Add(1)
		w.Header().Set("Content-Type", "image/png")
		w.Header().Set("Content-Length", "10")
		w.WriteHeader(200)
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "MEDIA_PUBLIC_ORIGIN": "https://media.example.invalid"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	s.mountMarketplace(mux)
	const base = "/api/marketplace/products"
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s actor%d: %d want%d %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	image := func(owner int64, name string) string {
		return fmt.Sprintf(`{"storageRef":"s3://fixture/chatnet/feed/%d/%s","name":%q,"sizeBytes":10,"contentType":"image/png","kind":"image"}`, owner, name, name)
	}
	draft := func(images string) string {
		return `{"title":"Fixture camera","description":"unique camera fixture","priceAmount":100,"priceUnit":"VND","stock":2,"category":"electronics","condition":"like_new","city":"Hồ Chí Minh","district":"Quận 1","images":` + images + `}`
	}
	call(0, "POST", base, draft("["+image(ids[1], "wrong.png")+"]"), 400)
	over := []string{}
	for i := 0; i < 11; i++ {
		over = append(over, image(ids[0], fmt.Sprintf("%d.png", i)))
	}
	call(0, "POST", base, draft("["+strings.Join(over, ",")+"]"), 400)
	if heads.Load() != 0 {
		t.Fatal("invalid owner/count contacted storage")
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'products',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM market_products p WHERE seller_id=$1),
 'carts',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.buyer_id,c.product_id),'[]') FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE p.seller_id=$1),
 'orders',(SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM market_orders o WHERE seller_id=$1),
 'items',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY i.order_id,i.product_id),'[]') FROM market_order_items i JOIN market_orders o ON o.id=i.order_id WHERE o.seller_id=$1),
 'history',(SELECT COALESCE(jsonb_agg(to_jsonb(h) ORDER BY h.id),'[]') FROM market_order_history h JOIN market_orders o ON o.id=h.order_id WHERE o.seller_id=$1),
 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY n.id),'[]') FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE o.seller_id=$1))::text`, ids[0]).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(event, predicate, method, path, body string, status int) {
		t.Helper()
		before := snapshot()
		name := fmt.Sprintf("fixture_product_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture product commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON market_products DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, event, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON market_products")
		call(0, method, path, body, status)
		if snapshot() != before {
			t.Fatalf("failed %s %s changed durable marketplace rows", method, path)
		}
	}
	failCommit("INSERT", fmt.Sprintf("NEW.seller_id=%d", ids[0]), "POST", base, draft("[]"), 503)
	var product marketProduct
	if e = json.Unmarshal(call(0, "POST", base, draft("["+image(ids[0], "first.png")+","+image(ids[0], "second.png")+"]"), 201), &product); e != nil || product.ID <= 0 {
		t.Fatal("draft result", e)
	}
	path := fmt.Sprintf("%s/%d", base, product.ID)
	call(1, "GET", path, "", 404)
	call(1, "PATCH", path, `{"title":"stolen"}`, 404)
	detail := func(actor int) marketProduct {
		t.Helper()
		var p marketProduct
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &p); e != nil {
			t.Fatal(e)
		}
		return p
	}
	item := detail(0)
	if item.Category != "electronics" || item.Condition != "like_new" || len(item.Images) != 2 || item.Images[0].Name != "first.png" || item.Images[1].Name != "second.png" || !strings.Contains(item.ImageURL, "first.png") || item.City != "Hồ Chí Minh" || item.District != "Quận 1" || item.SellerName != names[0] || !strings.Contains(item.SellerAvatarURL, names[0]) {
		t.Fatal("product metadata", item)
	}
	failCommit("UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.status='published'", product.ID), "POST", path+"/publish", "", 500)
	call(1, "GET", path, "", 404)
	if detail(0).Status != "draft" {
		t.Fatal("failed publish exposed draft")
	}
	call(0, "POST", path+"/publish", "", 200)
	list := func(actor int, url string) []marketProduct {
		t.Helper()
		var v struct{ Products []marketProduct }
		if e := json.Unmarshal(call(actor, "GET", url, "", 200), &v); e != nil {
			t.Fatal(e)
		}
		return v.Products
	}
	find := func(items []marketProduct, id int64) *marketProduct {
		for i := range items {
			if items[i].ID == id {
				return &items[i]
			}
		}
		return nil
	}
	if p := find(list(1, base+"?category=electronics&q=unique%20camera"), product.ID); p == nil || len(p.Images) != 1 || !strings.Contains(p.ImageURL, "first.png") || p.SellerName != names[0] {
		t.Fatal("list preview incorrect")
	}
	if find(list(1, base+"?category=home"), product.ID) != nil || find(list(1, base+"?q=unrelated"), product.ID) != nil {
		t.Fatal("filter ignored")
	}
	if heads.Load() != 2 {
		t.Fatal("listing queried storage")
	}
	call(0, "PATCH", path, `{"city":"12.34"}`, 400)
	call(0, "PATCH", path, `{"lat":12.34,"lng":45.67}`, 400)
	cart := fmt.Sprintf("/api/marketplace/cart/%d", product.ID)
	call(1, "PUT", cart, `{"quantity":1}`, 204)
	var order marketOrder
	if e = json.Unmarshal(call(1, "POST", "/api/marketplace/orders", fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":"product-price-fixture"}`, ids[0]), 201), &order); e != nil {
		t.Fatal(e)
	}
	failCommit("UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.price_amount=150", product.ID), "PATCH", path, `{"priceAmount":150,"title":"Edited fixture camera"}`, 503)
	if p := detail(1); p.PriceAmount != 100 || p.Title != item.Title || len(p.Images) != 2 {
		t.Fatal("failed product edit became visible")
	}
	call(0, "PATCH", path, `{"priceAmount":150,"title":"Edited fixture camera"}`, 200)
	var orderDetail struct {
		marketOrder
		Items []marketOrderItem
	}
	if e = json.Unmarshal(call(1, "GET", fmt.Sprintf("/api/marketplace/orders/%d", order.ID), "", 200), &orderDetail); e != nil || orderDetail.AmountTotal != 100 || orderDetail.Items[0].UnitPrice != 100 {
		t.Fatal("order price altered", e)
	}
	if p := detail(0); p.PriceAmount != 150 || len(p.Images) != 2 || p.Category != "electronics" {
		t.Fatal("partial edit lost fields")
	}
	t.Run("legacy_null_and_explicit_empty_patch", func(t *testing.T) {
		// Signed image URLs can rotate; compare all durable attachment metadata.
		stable := func(p marketProduct) marketProduct {
			p.ImageURL = ""
			for i := range p.Images {
				p.Images[i].URL = ""
			}
			return p
		}
		original := stable(detail(0))
		orderPath := fmt.Sprintf("/api/marketplace/orders/%d", order.ID)
		originalOrder := string(call(1, "GET", orderPath, "", 200))
		originalHeads := heads.Load()
		check := func(want marketProduct) {
			t.Helper()
			for _, actor := range []int{0, 1} {
				if got := stable(detail(actor)); !reflect.DeepEqual(got, want) {
					t.Fatalf("patch changed unrelated product fields for actor %d: got %+v want %+v", actor, got, want)
				}
			}
			if string(call(1, "GET", orderPath, "", 200)) != originalOrder {
				t.Fatal("product patch changed historical order")
			}
			if heads.Load() != originalHeads {
				t.Fatal("metadata-only patch revalidated stored images")
			}
		}
		call(0, "PATCH", path, `{"title":null,"description":null,"priceAmount":null,"priceUnit":null,"stock":null,"category":null,"condition":null,"city":null,"district":null,"images":null}`, 200)
		check(original)
		cleared := original
		cleared.Description, cleared.City, cleared.District, cleared.Stock = "", "", "", 0
		const clear = `{"description":"","city":"","district":"","stock":0}`
		for i := 0; i < 2; i++ {
			call(0, "PATCH", path, clear, 200)
			check(cleared)
		}
		restore, err := json.Marshal(map[string]any{
			"description": original.Description, "city": original.City,
			"district": original.District, "stock": original.Stock,
		})
		if err != nil {
			t.Fatal(err)
		}
		call(0, "PATCH", path, string(restore), 200)
		check(original)
	})
	failCommit("UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.status='archived'", product.ID), "POST", path+"/unpublish", "", 503)
	if p := detail(1); p.Status != "published" || p.PriceAmount != 150 {
		t.Fatal("failed unpublish changed product visibility")
	}
	call(0, "POST", path+"/unpublish", "", 200)
	call(1, "GET", path, "", 404)
	call(1, "PUT", cart, `{"quantity":1}`, 409)
	if find(list(1, base), product.ID) != nil || detail(0).Status != "archived" {
		t.Fatal("unpublish visibility")
	}
	call(1, "GET", fmt.Sprintf("/api/marketplace/orders/%d", order.ID), "", 200)
	call(0, "POST", path+"/publish", "", 200)
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if find(list(1, base), product.ID) != nil {
			t.Fatal("block list leak")
		}
		call(1, "GET", path, "", 404)
		call(1, "PUT", cart, `{"quantity":1}`, 409)
		var carts struct{ Items []marketCartLine }
		if e = json.Unmarshal(call(1, "GET", "/api/marketplace/cart", "", 200), &carts); e != nil {
			t.Fatal(e)
		}
		for _, v := range carts.Items {
			if v.ID == product.ID {
				t.Fatal("blocked cart leak")
			}
		}
		call(1, "POST", "/api/marketplace/orders", fmt.Sprintf(`{"sellerId":%d,"idempotencyKey":"block-fixture-%d"}`, ids[0], pair[0]), 409)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	// An older client can still create/publish products with the original body.
	var legacy marketProduct
	if e = json.Unmarshal(call(0, "POST", base, `{"title":"Old app fixture","description":"","priceAmount":10,"priceUnit":"VND","stock":1}`, 201), &legacy); e != nil {
		t.Fatal(e)
	}
	call(0, "POST", fmt.Sprintf("%s/%d/publish", base, legacy.ID), "", 200)
	if p := find(list(2, base+"?category=other"), legacy.ID); p == nil || p.Condition != "unspecified" || len(p.Images) != 0 || p.ImageURL != "" {
		t.Fatal("legacy product broken")
	}
	call(0, "PATCH", path, `{"images":[]}`, 200)
	if p := detail(0); len(p.Images) != 0 || p.ImageURL != "" {
		t.Fatal("images not cleared")
	}
}

func TestMarketProductWriteBoundaries(t *testing.T) {
	title160 := strings.Repeat("旅", 160)
	description4000 := strings.Repeat("🧳", 4000)
	city80 := strings.Repeat("京", 80)
	cases := []struct {
		name string
		body map[string]any
		want map[string]any // nil means rejected
	}{
		{"omitted", map[string]any{}, map[string]any{}},
		{"localized_trim", map[string]any{"title": "  Vé tàu  ", "description": "  東京\n서울  ", "priceUnit": " jpy ", "category": " esim_tickets ", "city": " Đà Nẵng ", "district": " Quận 1 ", "condition": " new "}, map[string]any{"title": "Vé tàu", "description": "  東京\n서울  ", "priceUnit": "JPY", "category": "esim_tickets", "city": "Đà Nẵng", "district": "Quận 1", "condition": "new"}},
		{"lower_limits", map[string]any{"title": "旅程", "description": "", "priceAmount": 1, "priceUnit": "US", "stock": 0, "city": "", "district": "", "images": []any{}}, map[string]any{"title": "旅程", "description": "", "priceAmount": 1, "priceUnit": "US", "stock": 0, "city": "", "district": "", "images": []any{}}},
		{"upper_limits", map[string]any{"title": title160, "description": description4000, "stock": 1000000, "city": city80, "priceUnit": strings.Repeat("A", 16)}, map[string]any{"title": title160, "description": description4000, "stock": 1000000, "city": city80, "priceUnit": strings.Repeat("A", 16)}},
		{"title_too_short", map[string]any{"title": " 旅 "}, nil},
		{"title_too_long", map[string]any{"title": title160 + "旅"}, nil},
		{"description_too_long", map[string]any{"description": description4000 + "🧳"}, nil},
		{"stock_negative", map[string]any{"stock": -1}, nil},
		{"stock_too_high", map[string]any{"stock": 1000001}, nil},
		{"zero_price", map[string]any{"priceAmount": 0}, nil},
		{"negative_price", map[string]any{"priceAmount": -1}, nil},
		{"short_unit", map[string]any{"priceUnit": "A"}, nil},
		{"long_unit", map[string]any{"priceUnit": strings.Repeat("A", 17)}, nil},
		{"unknown_category", map[string]any{"category": "cars"}, nil},
		{"unknown_condition", map[string]any{"condition": "excellent"}, nil},
		{"city_too_long", map[string]any{"city": city80 + "京"}, nil},
		{"district_too_long", map[string]any{"district": city80 + "京"}, nil},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			raw, err := json.Marshal(tc.body)
			if err != nil {
				t.Fatal(err)
			}
			var body marketProductWrite
			if err := json.Unmarshal(raw, &body); err != nil {
				t.Fatal(err)
			}
			if got := body.normalize(); got != (tc.want != nil) {
				t.Fatalf("normalize=%v want %v", got, tc.want != nil)
			}
			if tc.want == nil {
				return
			}
			wantRaw, err := json.Marshal(tc.want)
			if err != nil {
				t.Fatal(err)
			}
			var want marketProductWrite
			if err := json.Unmarshal(wantRaw, &want); err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(body, want) {
				t.Fatal("normalization changed fields unexpectedly")
			}
		})
	}
}
