package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type standardMarketScenario struct {
	Version          int
	Actors           []string
	Blocks           [][2]string
	ShopIntroduction string
	Products         []struct {
		Key, Title, Category, Condition, Currency, Status string
		Price                                             int64
		Stock, Images                                     int
	}
	Orders []struct {
		Key, Buyer, Currency, Tracking string
		Lines                          map[string]int
		Amount                         int64
		History                        []string
		Notices                        map[string][]string
	}
	PriceEdit struct {
		Product, Title string
		Price          int64
	}
	FinalStock map[string]int
	Review     struct {
		Rating, EditedRating   int
		Comment, EditedComment string
	}
	Reorder struct{ Added, Unavailable map[string]int }
}

func TestStandardMarketScenarioIntegration(t *testing.T) {
	raw, e := os.ReadFile("testdata/standard-market-v1/scenario.json")
	if e != nil {
		t.Fatal(e)
	}
	var data standardMarketScenario
	if e = json.Unmarshal(raw, &data); e != nil {
		t.Fatal(e)
	}
	if data.Version != 1 || len(data.Actors) != 6 || len(data.Products) != 6 || len(data.Orders) != 2 {
		t.Fatal("incomplete market scenario")
	}
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.NewWithConfig(ctx, cfg)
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
	const secret = "standard-market-fixture"
	marker := "qa_market_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	ids := map[string]int64{}
	tokens := map[string]string{}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		if uid := ids["owner"]; uid != 0 {
			if _, e := db.Exec(cleanup, "DELETE FROM market_orders WHERE seller_id=$1", uid); e != nil {
				t.Errorf("cleanup fixture orders: %v", e)
			}
		}
		for _, uid := range ids {
			if _, e := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", uid); e != nil {
				t.Errorf("cleanup fixture actor: %v", e)
			}
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for _, a := range data.Actors {
		name := marker + "_" + a
		var uid int64
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", name+"@example.invalid", name, a).Scan(&uid); e != nil {
			t.Fatal(e)
		}
		ids[a] = uid
		sid := uuid.NewString()
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sid)
		if n, err := rdb.Exists(ctx, active, revoked).Result(); err != nil || n != 0 {
			t.Fatal("fixture session cache already occupied", err)
		}
		defer func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, active, revoked).Err(); err != nil {
				t.Error(err)
			}
		}()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", name, uid, sid)
		tokens[a], e = authx.Sign(secret, uid, name, a, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	// Use the same original PNG as Feed/Chat; predeclare only the allowed
	// storage keys, and serve real bytes for the product detail preview.
	png, e := os.ReadFile("testdata/standard-scenario-v1/travel-test-pattern.png")
	if e != nil {
		t.Fatal(e)
	}
	objects := map[string]bool{}
	images := map[string][]mediax.AttachmentInput{}
	for _, p := range data.Products {
		for i := 0; i < p.Images; i++ {
			name := fmt.Sprintf("%s-%d.png", p.Key, i)
			key := fmt.Sprintf("chatnet/feed/%d/%s", ids["owner"], name)
			objects["/fixture/"+key] = true
			images[p.Key] = append(images[p.Key], mediax.AttachmentInput{StorageRef: "s3://fixture/" + key, Name: name, ContentType: "image/png", Kind: "image", SizeBytes: int64(len(png))})
		}
	}
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !objects[r.URL.Path] {
			http.NotFound(w, r)
			return
		}
		if r.Method != "HEAD" && r.Method != "GET" {
			t.Error("unexpected fixture storage method")
			w.WriteHeader(405)
			return
		}
		w.Header().Set("Content-Type", "image/png")
		http.ServeContent(w, r, "fixture.png", time.Time{}, bytes.NewReader(png))
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "MEDIA_PUBLIC_ORIGIN": "https://media.example.invalid"} {
		t.Setenv(k, v)
	}
	store := objectstore.NewFromEnv()
	mux := (&server{db: db, redis: rdb, jwtSecret: secret, storage: store}).routes()
	const base = "/api/marketplace"
	callWithT := func(t *testing.T, actor, method, path string, body any, want int) []byte {
		t.Helper()
		b, e := json.Marshal(body)
		if e != nil {
			t.Fatal(e)
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(b)).WithContext(ctx)
		if body == nil {
			r = httptest.NewRequest(method, path, nil).WithContext(ctx)
		}
		if actor != "" {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s %s got %d want %d: %s", actor, method, path, w.Code, want, w.Body.String())
		}
		return w.Body.Bytes()
	}
	call := func(actor, method, path string, body any, want int) []byte {
		t.Helper()
		return callWithT(t, actor, method, path, body, want)
	}
	decode := func(b []byte, out any) {
		t.Helper()
		if e = json.Unmarshal(b, out); e != nil {
			t.Fatal(e)
		}
	}
	products := map[string]int64{}
	productCreatedAt := map[string]string{}
	orders := map[string]int64{}
	productPath := func(k string) string { return fmt.Sprintf("%s/products/%d", base, products[k]) }
	cartPath := func(k string) string { return fmt.Sprintf("%s/cart/%d", base, products[k]) }
	orderPath := func(k string) string { return fmt.Sprintf("%s/orders/%d", base, orders[k]) }
	sellerPath := fmt.Sprintf("%s/sellers/%d", base, ids["owner"])
	call("owner", "PUT", base+"/sellers/me/introduction", map[string]string{"introduction": data.ShopIntroduction}, 200)
	for _, p := range data.Products {
		body := map[string]any{"title": p.Title, "description": "Synthetic catalog " + marker, "priceAmount": p.Price, "priceUnit": p.Currency, "stock": p.Stock, "category": p.Category, "condition": p.Condition, "city": "Hà Nội", "district": "Hoàn Kiếm"}
		if p.Images > 0 {
			body["images"] = images[p.Key]
		}
		var draft marketProduct
		decode(call("owner", "POST", base+"/products", body, 201), &draft)
		if draft.ID <= 0 || draft.Status != "draft" {
			t.Fatal("draft mismatch", draft)
		}
		products[p.Key] = draft.ID

		if p.Status != "draft" {
			call("owner", "POST", productPath(p.Key)+"/publish", nil, 200)
		}
		if p.Status == "archived" {
			call("owner", "POST", productPath(p.Key)+"/unpublish", nil, 200)
		}
	}
	for _, pair := range data.Blocks {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[pair[0]], ids[pair[1]])
	}
	blocked := func(a string) bool { return a == "blocked" || a == "reverse" }
	detail := func(a, k string) marketProduct {
		t.Helper()
		var p marketProduct
		decode(call(a, "GET", productPath(k), nil, 200), &p)
		return p
	}
	checkImages := func(got marketProduct, key string, preview bool) {
		t.Helper()
		want := images[key]
		if preview && len(want) > 1 {
			want = want[:1]
		}
		if len(got.Images) != len(want) {
			t.Fatalf("image count for %s: %d want %d", key, len(got.Images), len(want))
		}
		for i, img := range got.Images {
			expected := want[i]
			if img.Name != expected.Name || img.StorageRef != expected.StorageRef ||
				img.SizeBytes != expected.SizeBytes || img.Kind != expected.Kind || img.ContentType != expected.ContentType {
				t.Fatalf("product %s image %d metadata or order changed", key, i)
			}
		}
		if len(want) == 0 && got.ImageURL != "" ||
			len(want) > 0 && (got.ImageURL == "" || got.ImageURL != got.Images[0].URL) {
			t.Fatalf("product %s primary image mismatch", key)
		}
	}
	checkProducts := func(final bool) {
		t.Helper()
		for _, a := range data.Actors {
			details := make(map[int64]marketProduct, len(data.Products))
			for _, p := range data.Products {
				visible := a == "owner" || (!blocked(a) && p.Status == "published")
				if !visible {
					call(a, "GET", productPath(p.Key), nil, 404)
					continue
				}
				got := detail(a, p.Key)
				title, price, stock := p.Title, p.Price, p.Stock
				if final {
					stock = data.FinalStock[p.Key]
					if p.Key == data.PriceEdit.Product {
						title, price = data.PriceEdit.Title, data.PriceEdit.Price
					}
				}
				if got.ID != products[p.Key] || got.SellerID != ids["owner"] || got.Title != title || got.PriceAmount != price || got.PriceUnit != p.Currency || got.Stock != stock || got.Status != p.Status || got.Category != p.Category || got.Condition != p.Condition || len(got.Images) != p.Images {
					t.Fatal("product projection mismatch", a, p.Key, got)
				}
				if !final && productCreatedAt[p.Key] == "" {
					// Draft creation returns ID/status only; the first detail
					// request supplies the persisted creation time.
					productCreatedAt[p.Key] = got.CreatedAt
				}
				if got.Description != "Synthetic catalog "+marker || got.City != "Hà Nội" || got.District != "Hoàn Kiếm" ||
					got.SellerUsername != marker+"_owner" || got.SellerName != "owner" || got.CreatedAt == "" || got.CreatedAt != productCreatedAt[p.Key] {
					t.Fatalf("product %s durable profile fields changed", p.Key)
				}
				checkImages(got, p.Key, false)
				details[got.ID] = got
			}
			// ID tie-breaker for equal-price products; no currency conversion implied.
			want := []string{}
			if !blocked(a) {
				for _, p := range data.Products {
					if p.Status == "published" {
						want = append(want, p.Key)
					}
				}
			}
			price := func(k string) int64 {
				if final && k == data.PriceEdit.Product {
					return data.PriceEdit.Price
				}
				for _, p := range data.Products {
					if p.Key == k {
						return p.Price
					}
				}
				return 0
			}
			sort.Slice(want, func(i, j int) bool {
				if price(want[i]) != price(want[j]) {
					return price(want[i]) < price(want[j])
				}
				return products[want[i]] > products[want[j]]
			})
			idsWant := []int64{}
			for _, k := range want {
				idsWant = append(idsWant, products[k])
			}
			seen := []int64{}
			before, beforePrice := int64(0), int64(0)
			for i := 0; i <= len(data.Products); i++ {
				q := base + "/products?limit=1&sort=price_asc&q=" + url.QueryEscape(marker)
				if before > 0 {
					q += fmt.Sprintf("&before=%d&beforePrice=%d", before, beforePrice)
				}
				var page struct {
					Products                    []marketProduct
					NextBefore, NextBeforePrice *int64
				}
				decode(call(a, "GET", q, nil, 200), &page)
				if len(page.Products) > 1 {
					t.Fatal("page exceeded limit")
				}
				for _, p := range page.Products {
					if len(seen) >= len(want) || p.ID != products[want[len(seen)]] {
						t.Fatal("catalog preview order mismatch")
					}
					checkImages(p, want[len(seen)], true)
					seen = append(seen, p.ID)
					d, ok := details[p.ID]
					if !ok || p.Status != "published" || len(p.Images) > 1 ||
						p.Title != d.Title || p.Description != d.Description || p.PriceAmount != d.PriceAmount ||
						p.PriceUnit != d.PriceUnit || p.Stock != d.Stock || p.Category != d.Category ||
						p.Condition != d.Condition || p.City != d.City || p.District != d.District ||
						p.CreatedAt != d.CreatedAt || p.SellerID != d.SellerID || p.SellerName != d.SellerName ||
						p.SellerUsername != d.SellerUsername {
						t.Fatalf("catalog preview disagrees with product %d detail", p.ID)
					}
				}
				if page.NextBefore == nil {
					break
				}
				if page.NextBeforePrice == nil || *page.NextBefore == before {
					t.Fatal("invalid price cursor")
				}
				before, beforePrice = *page.NextBefore, *page.NextBeforePrice
			}
			if !slices.Equal(seen, idsWant) {
				t.Fatal("catalog page mismatch", a, seen, idsWant)
			}
		}
	}
	checkProducts(false)
	// Signed product URL points only to the known local fixture, never to a live provider.
	got := detail("friend", "camera")
	for _, img := range got.Images {
		u, e := url.Parse(img.URL)
		if e != nil || u.Scheme+"://"+u.Host != provider.URL {
			t.Fatal("unexpected media URL")
		}
		resp, e := provider.Client().Get(img.URL)
		if e != nil {
			t.Fatal(e)
		}
		b, e := io.ReadAll(io.LimitReader(resp.Body, 4096))
		resp.Body.Close()
		if e != nil || resp.StatusCode != 200 || !bytes.Equal(b, png) {
			t.Fatal("image bytes changed")
		}
	}
	var mine struct{ Products []marketProduct }
	decode(call("owner", "GET", base+"/products/mine?q="+url.QueryEscape(marker), nil, 200), &mine)
	if len(mine.Products) != len(data.Products) {
		t.Fatal("private draft missing")
	}
	var filtered struct{ Products []marketProduct }
	decode(call("friend", "GET", base+"/products?category=electronics&city=Ha%20Noi&q="+url.QueryEscape(marker), nil, 200), &filtered)
	if len(filtered.Products) != 2 {
		t.Fatal("category/location filter")
	}
	call("friend", "PATCH", productPath("camera"), map[string]int{"stock": 999}, 404)
	call("friend", "POST", productPath("raincoat")+"/publish", nil, 404)
	call("owner", "POST", base+"/products", map[string]any{"title": "wrong image", "priceAmount": 100, "priceUnit": "VND", "images": []mediax.AttachmentInput{{StorageRef: fmt.Sprintf("s3://fixture/chatnet/feed/%d/foreign.png", ids["friend"]), Name: "foreign.png", Kind: "image", SizeBytes: int64(len(png)), ContentType: "image/png"}}}, 400)
	for _, a := range []string{"blocked", "reverse"} {
		call(a, "GET", sellerPath, nil, 404)
		call(a, "PUT", cartPath("camera"), map[string]int{"quantity": 1}, 409)
		call(a, "POST", base+"/orders", map[string]any{"sellerId": ids["owner"], "idempotencyKey": "denied-" + a}, 409)
	}
	call("owner", "PUT", cartPath("camera"), map[string]int{"quantity": 1}, 409)
	call("friend", "PUT", cartPath("raincoat"), map[string]int{"quantity": 1}, 409)
	call("friend", "PUT", cartPath("archived"), map[string]int{"quantity": 1}, 409)
	call("friend", "PUT", cartPath("camera"), map[string]int{"quantity": 5}, 409)
	call("friend", "PUT", cartPath("camera"), map[string]int{"quantity": 0}, 400)
	putCart := func(a, k string, n int) { call(a, "PUT", cartPath(k), map[string]int{"quantity": n}, 204) }
	checkCart := func(a string, want map[string]int) {
		t.Helper()
		var v struct{ Items []marketCartLine }
		decode(call(a, "GET", base+"/cart", nil, 200), &v)
		if len(v.Items) != len(want) {
			t.Fatalf("cart count mismatch %s got %d want %d", a, len(v.Items), len(want))
		}
		for _, row := range v.Items {
			found := false
			for k, n := range want {
				if row.ID == products[k] && row.Quantity == n {
					found = true
				}
			}
			if !found {
				t.Fatalf("cart line mismatch %s product=%d qty=%d", a, row.ID, row.Quantity)
			}
		}
	}
	stock := func(k string, want int) {
		t.Helper()
		if p := detail("owner", k); p.Stock != want {
			t.Fatalf("stock %s got %d want %d", k, p.Stock, want)
		}
	}
	checkoutBody := func(key string) map[string]any {
		return map[string]any{"sellerId": ids["owner"], "idempotencyKey": "fixture-" + key}
	}
	// The basket may contain different currencies, but one checkout cannot
	// charge or reserve such a mixture. No actual payment is involved.
	putCart("stranger", "bag", 1)
	putCart("stranger", "usd", 1)
	call("stranger", "POST", base+"/orders", checkoutBody("mixed-unit"), 409)
	checkCart("stranger", map[string]int{"bag": 1, "usd": 1})
	stock("bag", 3)
	stock("usd", 2)
	call("stranger", "DELETE", cartPath("bag"), nil, 204)
	call("stranger", "DELETE", cartPath("usd"), nil, 204)
	putCart("stranger", "camera", 1)
	for _, o := range data.Orders {
		for k, n := range o.Lines {
			putCart(o.Buyer, k, n)
			putCart(o.Buyer, k, n)
		}
		checkCart(o.Buyer, o.Lines)
	}
	subs := map[string]*redis.PubSub{}
	for _, a := range data.Actors {
		sub := rdb.Subscribe(ctx, authx.UserChannel(ids[a]))
		defer sub.Close()
		deadline, stop := context.WithTimeout(ctx, 3*time.Second)
		_, e := sub.Receive(deadline)
		stop()
		if e != nil {
			t.Fatal(e)
		}
		subs[a] = sub
	}
	fanout := func(label string, want []string) {
		t.Helper()
		barrier := marker + "-" + label + "-" + uuid.NewString()
		for _, a := range data.Actors {
			deadline, stop := context.WithTimeout(ctx, 3*time.Second)
			if e := rdb.Publish(deadline, authx.UserChannel(ids[a]), barrier).Err(); e != nil {
				stop()
				t.Fatal(e)
			}
			seen := 0
			for {
				n, e := subs[a].ReceiveMessage(deadline)
				if e != nil {
					stop()
					t.Fatal(e)
				}
				if n.Payload == barrier {
					break
				}
				if n.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
					stop()
					t.Fatalf("unexpected realtime event for %s", a)
				}
				seen++
			}
			stop()
			n := 0
			if slices.Contains(want, a) {
				n = 1
			}
			if seen != n {
				t.Fatalf("notice fanout %s %s got %d want %d", label, a, seen, n)
			}
		}
	}
	// The existing lifecycle test checks a failed confirmation notice. Exercise
	// checkout and the other transitions at COMMIT using the standard basket.
	snapshot := func(t *testing.T) string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, `WITH po AS (SELECT id FROM market_products WHERE seller_id=$1),
		 ord AS (SELECT id FROM market_orders WHERE seller_id=$1)
		 SELECT jsonb_build_object(
		 'products',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM market_products p WHERE id IN (SELECT id FROM po)),
		 'cart',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY buyer_id,product_id),'[]') FROM market_cart_items c WHERE product_id IN (SELECT id FROM po)),
		 'orders',(SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM market_orders o WHERE id IN (SELECT id FROM ord)),
		 'items',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY order_id,product_id),'[]') FROM market_order_items i WHERE order_id IN (SELECT id FROM ord)),
		 'history',(SELECT COALESCE(jsonb_agg(to_jsonb(h) ORDER BY id),'[]') FROM market_order_history h WHERE order_id IN (SELECT id FROM ord)),
		 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM market_order_notifications n WHERE order_id IN (SELECT id FROM ord)),
		 'reviews',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY order_id),'[]') FROM market_order_reviews r WHERE order_id IN (SELECT id FROM ord)))::text`, ids["owner"]).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	type orderRead struct{ actor, path string }
	failCommit := func(label, event, predicate, actor, method, path string, body any, reads []orderRead) {
		t.Helper()
		before := snapshot(t)
		projections := make([][]byte, len(reads))
		for i, r := range reads {
			projections[i] = call(r.actor, "GET", r.path, nil, 200)
		}
		if !t.Run(label, func(t *testing.T) {
			ident := pgx.Identifier{"fixture_order_commit_" + marker}.Sanitize()
			create := func(query string) {
				t.Helper()
				if _, err := db.Exec(ctx, query); err != nil {
					t.Fatal(err)
				}
			}
			drop := func(query string) {
				t.Cleanup(func() {
					cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
					defer stop()
					if _, err := db.Exec(cleanup, query); err != nil {
						t.Error(err)
					}
				})
			}
			create("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture order commit fault'; END $$")
			drop("DROP FUNCTION " + ident + "()")
			create(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON market_orders DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, predicate, ident))
			drop("DROP TRIGGER " + ident + " ON market_orders")
			callWithT(t, actor, method, path, body, 503)
		}) {
			t.FailNow()
		}
		if snapshot(t) != before {
			t.Fatalf("%s changed durable inventory, cart, order, history or notices", label)
		}
		for i, r := range reads {
			if !bytes.Equal(projections[i], call(r.actor, "GET", r.path, nil, 200)) {
				t.Fatalf("%s changed visible order or inbox for %s", label, r.actor)
			}
		}
		fanout(label, nil)
	}
	inboxPath := "/api/feed/notifications?limit=100"
	for _, o := range data.Orders {
		var got, replay marketOrder
		failCommit(o.Key+" checkout commit failure", "INSERT", fmt.Sprintf("NEW.seller_id=%d AND NEW.buyer_id=%d", ids["owner"], ids[o.Buyer]), o.Buyer, "POST", base+"/orders", checkoutBody(o.Key), []orderRead{{"owner", base + "/orders/seller"}, {o.Buyer, base + "/orders"}, {"owner", inboxPath}, {o.Buyer, inboxPath}})
		checkCart(o.Buyer, o.Lines)
		decode(call(o.Buyer, "POST", base+"/orders", checkoutBody(o.Key), 201), &got)
		orders[o.Key] = got.ID
		fanout(o.Key+"-checkout", []string{"owner"})
		if got.ID <= 0 || got.AmountTotal != o.Amount || got.PriceUnit != o.Currency || got.Status != "pending_confirmation" || !got.InventoryReserved {
			t.Fatal("checkout mismatch", got)
		}
		checkCart(o.Buyer, nil)
		decode(call(o.Buyer, "POST", base+"/orders", checkoutBody(o.Key), 200), &replay)
		fanout(o.Key+"-replay", nil)
		if replay != got {
			t.Fatal("checkout replay changed receipt")
		}
		// Successful checkout atomically removes the ordered cart snapshot.
		// The preceding failed commit preserves it; replay must not recreate it.
		checkCart(o.Buyer, nil)
	}
	stock("camera", 0)
	stock("adapter", 0)
	call("stranger", "POST", base+"/orders", checkoutBody("unavailable"), 409)
	fanout("unavailable", nil)
	checkCart("stranger", map[string]int{"camera": 1})
	call("stranger", "DELETE", cartPath("camera"), nil, 204)
	stock("camera", 0)
	call("friend", "POST", orderPath("received")+"/review", map[string]int{"rating": 5}, 409)
	call("stranger", "GET", orderPath("received"), nil, 404)
	call("stranger", "PUT", orderPath("received")+"/status", map[string]string{"status": "cancelled"}, 404)
	call("friend", "PUT", orderPath("received")+"/status", map[string]string{"status": "confirmed"}, 403)
	call("owner", "PUT", orderPath("received")+"/status", map[string]string{"status": "shipping", "trackingCode": "bad"}, 409)
	finalOrders := map[int64]marketOrder{}
	var previous marketOrder
	for _, v := range []struct{ actor, status, tracking string }{{"owner", "confirmed", ""}, {"owner", "shipping", data.Orders[0].Tracking}, {"friend", "received", ""}} {
		body := map[string]string{"status": v.status}
		if v.tracking != "" {
			body["trackingCode"] = v.tracking
		}
		if v.status != "confirmed" {
			failCommit(v.status+" commit failure", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.status='%s'", orders["received"], v.status), v.actor, "PUT", orderPath("received")+"/status", body, []orderRead{{"owner", orderPath("received")}, {"friend", orderPath("received")}, {"owner", inboxPath}, {"friend", inboxPath}})
		}
		var updated, replay marketOrder
		decode(call(v.actor, "PUT", orderPath("received")+"/status", body, 200), &updated)
		fanout(v.status, []string{"friend"})
		wantTracking := ""
		if v.status != "confirmed" {
			wantTracking = data.Orders[0].Tracking
		}
		if updated.ID != orders["received"] || updated.SellerID != ids["owner"] || updated.BuyerID != ids["friend"] || updated.AmountTotal != data.Orders[0].Amount || updated.PriceUnit != data.Orders[0].Currency || updated.CreatedAt == "" || updated.Status != v.status || updated.TrackingCode != wantTracking || updated.InventoryReserved != (v.status == "confirmed") {
			t.Fatal("transition order metadata mismatch", v.status)
		}
		if previous.ID != 0 && updated.CreatedAt != previous.CreatedAt {
			t.Fatal("transition changed order creation time")
		}
		decode(call(v.actor, "PUT", orderPath("received")+"/status", body, 200), &replay)
		fanout(v.status+"-replay", nil)
		if replay != updated {
			t.Fatal("transition replay changed order metadata", v.status)
		}
		previous = updated
		stock("camera", 0)
	}
	finalOrders[previous.ID] = previous
	call("friend", "PUT", orderPath("received")+"/status", map[string]string{"status": "cancelled"}, 409)
	cancelBody := map[string]string{"status": "cancelled"}
	failCommit("cancel commit failure", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.status='cancelled'", orders["cancelled"]), "member", "PUT", orderPath("cancelled")+"/status", cancelBody, []orderRead{{"owner", orderPath("cancelled")}, {"member", orderPath("cancelled")}, {"owner", inboxPath}, {"member", inboxPath}})
	stock("camera", 0)
	var cancelled, cancelReplay marketOrder
	decode(call("member", "PUT", orderPath("cancelled")+"/status", cancelBody, 200), &cancelled)
	fanout("cancel", []string{"owner", "member"})
	if cancelled.ID != orders["cancelled"] || cancelled.SellerID != ids["owner"] || cancelled.BuyerID != ids["member"] || cancelled.AmountTotal != data.Orders[1].Amount || cancelled.PriceUnit != data.Orders[1].Currency || cancelled.CreatedAt == "" || cancelled.Status != "cancelled" || cancelled.InventoryReserved || cancelled.TrackingCode != "" {
		t.Fatal("cancelled order metadata mismatch")
	}
	stock("camera", 2)
	decode(call("member", "PUT", orderPath("cancelled")+"/status", cancelBody, 200), &cancelReplay)
	fanout("cancel-replay", nil)
	if cancelReplay != cancelled {
		t.Fatal("cancellation replay changed order metadata")
	}
	finalOrders[cancelled.ID] = cancelled
	stock("camera", 2)
	call("owner", "PUT", orderPath("cancelled")+"/status", map[string]string{"status": "confirmed"}, 409)
	call("member", "POST", orderPath("cancelled")+"/review", map[string]int{"rating": 5}, 409)
	call("owner", "PATCH", productPath(data.PriceEdit.Product), map[string]any{"title": data.PriceEdit.Title, "priceAmount": data.PriceEdit.Price}, 200)

	reviewPath := orderPath("received") + "/review"
	call("friend", "POST", reviewPath, map[string]int{"rating": 6}, 400)
	call("stranger", "POST", reviewPath, map[string]int{"rating": 5}, 404)
	call("owner", "POST", reviewPath, map[string]int{"rating": 5}, 404)
	body := map[string]any{"rating": data.Review.Rating, "comment": data.Review.Comment}
	call("friend", "POST", reviewPath, body, 201)
	call("friend", "POST", reviewPath, body, 409)
	call("friend", "PATCH", reviewPath, map[string]any{"rating": data.Review.EditedRating, "comment": data.Review.EditedComment}, 200)
	// Reorder sees the new price/availability but must not mutate historical
	// order snapshots or increment the cart on a repeated click.
	for range 2 {
		var v struct {
			Added, Unavailable []struct {
				ProductID int64
				Quantity  int
			}
		}
		decode(call("friend", "POST", orderPath("received")+"/reorder", nil, 200), &v)
		if len(v.Added) != len(data.Reorder.Added) || len(v.Unavailable) != len(data.Reorder.Unavailable) {
			t.Fatal("reorder availability mismatch", v)
		}
		for _, row := range v.Added {
			found := false
			for k, n := range data.Reorder.Added {
				if row.ProductID == products[k] && row.Quantity == n {
					found = true
				}
			}
			if !found {
				t.Fatal("reorder added mismatch", row)
			}
		}
		for _, row := range v.Unavailable {
			found := false
			for k, n := range data.Reorder.Unavailable {
				if row.ProductID == products[k] && row.Quantity == n {
					found = true
				}
			}
			if !found {
				t.Fatal("reorder unavailable mismatch", row)
			}
		}
	}
	checkCart("friend", data.Reorder.Added)
	call("stranger", "POST", orderPath("received")+"/reorder", nil, 404)

	// Preserve snapshots and role-scoped notification rows across reapply and
	// fresh connections rather than trusting responses from the original sender.
	reopened, e := pgxpool.NewWithConfig(ctx, cfg.Copy())
	if e != nil {
		t.Fatal(e)
	}
	defer reopened.Close()
	if e = database.Migrate(ctx, reopened); e != nil {
		t.Fatal(e)
	}
	mux = (&server{db: reopened, redis: rdb, jwtSecret: secret, storage: store}).routes()
	checkProducts(true)
	for _, o := range data.Orders {
		var replay marketOrder
		var expectedCart map[string]int
		if o.Buyer == "friend" {
			expectedCart = data.Reorder.Added
		}
		checkCart(o.Buyer, expectedCart)
		decode(call(o.Buyer, "POST", base+"/orders", checkoutBody(o.Key), 200), &replay)
		checkCart(o.Buyer, expectedCart)
		if replay.ID != orders[o.Key] || replay.Status != o.History[len(o.History)-1] || replay.AmountTotal != o.Amount || replay.PriceUnit != o.Currency || replay.InventoryReserved {
			t.Fatal("restarted checkout replay mismatch", o.Key)
		}
		fanout(o.Key+"-restarted-replay", nil)
	}
	call("friend", "POST", base+"/orders", map[string]any{"sellerId": ids["stranger"], "idempotencyKey": "fixture-received"}, 409)
	fanout("checkout-key-conflict", nil)
	for k, n := range data.FinalStock {
		stock(k, n)
	}
	var filteredSales struct{ Orders []marketSellerOrder }
	decode(call("owner", "GET", base+"/orders/seller?status=received", nil, 200), &filteredSales)
	if len(filteredSales.Orders) != 1 || filteredSales.Orders[0].marketOrder != finalOrders[orders["received"]] {
		t.Fatal("seller status filter")
	}
	orderItems := map[int64][]marketOrderItem{}
	orderViews := map[int64][]byte{}
	for _, o := range data.Orders {
		for _, a := range data.Actors {
			if a != "owner" && a != o.Buyer {
				call(a, "GET", orderPath(o.Key), nil, 404)
				continue
			}
			var d struct {
				marketOrder
				Items   []marketOrderItem
				History []marketOrderEvent
			}
			raw := call(a, "GET", orderPath(o.Key), nil, 200)
			decode(raw, &d)
			if d.marketOrder != finalOrders[orders[o.Key]] {
				t.Fatal("detail differs from final transition", o.Key)
			}
			if previous, ok := orderViews[d.ID]; ok && !bytes.Equal(previous, raw) {
				t.Fatal("buyer and seller order detail disagree", o.Key)
			}
			orderViews[d.ID] = raw
			orderItems[d.ID] = d.Items
			if d.ID != orders[o.Key] || d.SellerID != ids["owner"] || d.BuyerID != ids[o.Buyer] || d.AmountTotal != o.Amount || d.PriceUnit != o.Currency || d.Status != o.History[len(o.History)-1] || d.TrackingCode != o.Tracking || d.InventoryReserved || len(d.Items) != len(o.Lines) || len(d.History) != len(o.History) {
				t.Fatal("order projection mismatch", a, o.Key, d)
			}
			seen := map[int64]bool{}
			sum := int64(0)
			for _, row := range d.Items {
				ok := false
				for _, p := range data.Products {
					if q, n := o.Lines[p.Key]; n && row.ProductID == products[p.Key] && row.Quantity == q && row.Title == p.Title && row.UnitPrice == p.Price {
						ok = true
					}
				}
				if !ok || seen[row.ProductID] {
					t.Fatal("historical line changed", row)
				}
				seen[row.ProductID] = true
				sum += int64(row.Quantity) * row.UnitPrice
			}
			if sum != o.Amount {
				t.Fatal("incorrect amount sum", o.Key)
			}
			for i, h := range d.History {
				role := "buyer"
				if h.Status == "confirmed" || h.Status == "shipping" {
					role = "seller"
				}
				if h.ActorRole == nil || *h.ActorRole != role {
					t.Fatal("history actor mismatch", h.Status)
				}
				if h.Status == "shipping" || h.Status == "received" {
					if h.TrackingCode != o.Tracking {
						t.Fatal("tracking history mismatch")
					}
				}
				if h.Status != o.History[i] || h.CreatedAt == "" || (i == 0 && h.CreatedAt != d.CreatedAt) || (i > 0 && h.CreatedAt < d.History[i-1].CreatedAt) {
					t.Fatal("order history or chronology mismatch", o.Key)
				}
			}
		}
	}
	receivedSale := filteredSales.Orders[0]
	if receivedSale.BuyerName != "friend" || receivedSale.BuyerUsername != marker+"_friend" || !slices.Equal(receivedSale.Items, orderItems[receivedSale.ID]) {
		t.Fatal("filtered seller order summary differs from detail")
	}
	for _, a := range data.Actors {
		for _, sale := range []bool{false, true} {
			p := base + "/orders"
			if sale {
				p += "/seller"
			}
			want := []int64{}
			for i := len(data.Orders) - 1; i >= 0; i-- {
				o := data.Orders[i]
				if (sale && a == "owner") || (!sale && a == o.Buyer) {
					want = append(want, orders[o.Key])
				}
			}
			seen := []int64{}
			before := int64(0)
			for i := 0; i <= len(data.Orders); i++ {
				q := p + "?limit=1"
				if before > 0 {
					q += fmt.Sprintf("&before=%d", before)
				}
				var page struct{ Orders []marketSellerOrder }
				decode(call(a, "GET", q, nil, 200), &page)
				if len(page.Orders) == 0 {
					break
				}
				if len(page.Orders) != 1 {
					t.Fatal("order page limit")
				}
				row := page.Orders[0]
				if expected, ok := finalOrders[row.ID]; !ok || row.marketOrder != expected {
					t.Fatal("order page differs from final transition")
				}
				if sale {
					buyer := ""
					for _, spec := range data.Orders {
						if orders[spec.Key] == row.ID {
							buyer = spec.Buyer
							break
						}
					}
					if row.BuyerName != buyer || row.BuyerUsername != marker+"_"+buyer || !slices.Equal(row.Items, orderItems[row.ID]) {
						t.Fatal("seller order line snapshot differs from detail")
					}
				}
				before = row.ID
				seen = append(seen, before)
			}
			if !slices.Equal(seen, want) {
				t.Fatal("role order page mismatch", a, sale, seen, want)
			}
		}
	}

	type notice struct {
		Source, Kind, OrderStatus string
		ID, OrderID               int64
		ReadAt                    *time.Time
	}
	center := func(a string) []notice {
		t.Helper()
		var out struct {
			Items        []notice
			UnreadCounts map[string]int
		}
		decode(call(a, "GET", "/api/feed/notifications?limit=100", nil, 200), &out)
		n := 0
		for _, v := range out.Items {
			if v.Source != "order" || v.Kind != "order_status" {
				t.Fatal("unexpected notification source", v)
			}
			if v.ReadAt == nil {
				n++
			}
		}
		if out.UnreadCounts["all"] != n {
			t.Fatal("unread count mismatch", a)
		}
		return out.Items
	}
	var readTarget int64
	for _, a := range data.Actors {
		expected := map[string]bool{}
		for _, o := range data.Orders {
			for _, status := range o.Notices[a] {
				expected[fmt.Sprintf("%d/%s", orders[o.Key], status)] = true
			}
		}
		rows := center(a)
		if len(rows) != len(expected) {
			t.Fatal("notice count mismatch", a, rows, expected)
		}
		for _, v := range rows {
			k := fmt.Sprintf("%d/%s", v.OrderID, v.OrderStatus)
			if !expected[k] {
				t.Fatal("unexpected notice", a, v)
			}
			delete(expected, k)
			if a == "friend" && v.OrderStatus == "received" {
				readTarget = v.ID
			}
		}
	}
	if readTarget <= 0 {
		t.Fatal("missing notice")
	}
	mark := fmt.Sprintf("/api/feed/notifications/order/%d/read", readTarget)
	call("stranger", "POST", mark, nil, 404)
	call("friend", "POST", mark, nil, 204)
	fanout("read", []string{"friend"})
	var readAt time.Time
	for _, n := range center("friend") {
		if n.ID == readTarget && n.ReadAt != nil {
			readAt = *n.ReadAt
		}
	}
	if readAt.IsZero() {
		t.Fatal("notice not read")
	}
	call("friend", "POST", mark, nil, 204)
	fanout("read-replay", []string{"friend"})
	for _, n := range center("friend") {
		if n.ID == readTarget && (n.ReadAt == nil || !n.ReadAt.Equal(readAt)) {
			t.Fatal("read replay changed timestamp")
		}
	}
	var shop struct {
		ActiveCount, SoldCount, ReviewCount int
		AverageRating                       *float64
		Introduction                        string
	}
	decode(call("stranger", "GET", sellerPath, nil, 200), &shop)
	if shop.ActiveCount != 4 || shop.SoldCount != 3 || shop.ReviewCount != 1 || shop.AverageRating == nil || *shop.AverageRating != float64(data.Review.EditedRating) || shop.Introduction != data.ShopIntroduction {
		t.Fatal("store metrics mismatch", shop)
	}
	var reviews struct{ Reviews []marketReview }
	decode(call("stranger", "GET", sellerPath+"/reviews", nil, 200), &reviews)
	if len(reviews.Reviews) != 1 || reviews.Reviews[0].OrderID != orders["received"] || reviews.Reviews[0].Rating != data.Review.EditedRating || reviews.Reviews[0].Comment != data.Review.EditedComment {
		t.Fatal("review projection mismatch", reviews)
	}
	// A viewer's block of a reviewer hides only that review; quantities sold
	// and the durable review are unchanged.
	for _, p := range [][2]string{{"stranger", "friend"}, {"friend", "stranger"}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[p[0]], ids[p[1]])
		decode(call("stranger", "GET", sellerPath+"/reviews", nil, 200), &reviews)
		if len(reviews.Reviews) != 0 {
			t.Fatal("blocked reviewer leaked")
		}
		shop.AverageRating = nil
		decode(call("stranger", "GET", sellerPath, nil, 200), &shop)
		if shop.ReviewCount != 0 || shop.SoldCount != 3 || shop.AverageRating != nil {
			t.Fatal("blocked reviewer metrics", shop)
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[p[0]], ids[p[1]])
	}
	checkCart("friend", data.Reorder.Added)
	var count int
	for _, v := range []struct {
		query string
		want  int
	}{
		{"SELECT count(*) FROM market_products WHERE seller_id=$1", 6},
		{"SELECT count(*) FROM market_orders WHERE seller_id=$1", 2},
		{"SELECT count(*) FROM market_order_items i JOIN market_orders o ON o.id=i.order_id WHERE o.seller_id=$1", 3},
		{"SELECT count(*) FROM market_order_history h JOIN market_orders o ON o.id=h.order_id WHERE o.seller_id=$1", 6},
		{"SELECT count(*) FROM market_order_notifications n JOIN market_orders o ON o.id=n.order_id WHERE o.seller_id=$1", 7},
		{"SELECT count(*) FROM market_order_reviews r JOIN market_orders o ON o.id=r.order_id WHERE o.seller_id=$1", 1},
		{"SELECT count(*) FROM market_cart_items c JOIN market_products p ON p.id=c.product_id WHERE p.seller_id=$1", 1},
	} {
		if e = db.QueryRow(ctx, v.query, ids["owner"]).Scan(&count); e != nil || count != v.want {
			t.Fatalf("durable rows %s got %d want %d err=%v", v.query, count, v.want, e)
		}
	}

	// Restocking a previously unavailable line should make an old order
	// reorderable again without rewriting the historical invoice or review.
	historical := map[string]json.RawMessage{}
	decode([]byte(snapshot(t)), &historical)
	receivedBefore := call("friend", "GET", orderPath("received"), nil, 200)
	cancelledBefore := call("member", "GET", orderPath("cancelled"), nil, 200)
	restockPrice := int64(60000)
	call("owner", "PATCH", productPath("adapter"), map[string]any{"stock": 2, "priceAmount": restockPrice}, 200)
	stock("adapter", 2)
	type reorderLine struct {
		ProductID int64 `json:"productId"`
		Quantity  int   `json:"quantity"`
	}
	for range 2 {
		var result struct{ Added, Unavailable []reorderLine }
		decode(call("friend", "POST", orderPath("received")+"/reorder", nil, 200), &result)
		if len(result.Unavailable) != 0 || len(result.Added) != 2 {
			t.Fatal("restock reorder mismatch", result)
		}
		got := map[int64]int{}
		for _, row := range result.Added {
			got[row.ProductID] = row.Quantity
		}
		if got[products["camera"]] != 2 || got[products["adapter"]] != 1 {
			t.Fatal("restocked reorder quantities", got)
		}
	}
	cartState := func(cameraStatus string) {
		t.Helper()
		checkCart("friend", map[string]int{"camera": 2, "adapter": 1})
		var v struct{ Items []marketCartLine }
		decode(call("friend", "GET", base+"/cart", nil, 200), &v)
		for _, row := range v.Items {
			switch row.ID {
			case products["camera"]:
				if row.Status != cameraStatus || row.PriceAmount != data.PriceEdit.Price || row.Title != data.PriceEdit.Title || row.Stock != 2 {
					t.Fatal("camera cart projection mismatch", row)
				}
			case products["adapter"]:
				if row.Status != "published" || row.PriceAmount != restockPrice || row.Stock != 2 {
					t.Fatal("adapter cart projection mismatch", row)
				}
			default:
				t.Fatal("unexpected cart product", row.ID)
			}
		}
	}
	cartState("published")
	call("owner", "POST", productPath("camera")+"/unpublish", nil, 200)
	cartState("archived")
	decode(call("stranger", "GET", sellerPath, nil, 200), &shop)
	if shop.ActiveCount != 3 || shop.SoldCount != 3 || shop.ReviewCount != 1 {
		t.Fatal("unpublish altered past sales or review", shop)
	}
	call("owner", "POST", productPath("camera")+"/publish", nil, 200)
	cartState("published")
	decode(call("stranger", "GET", sellerPath, nil, 200), &shop)
	if shop.ActiveCount != 4 || shop.SoldCount != 3 || shop.ReviewCount != 1 || shop.AverageRating == nil || *shop.AverageRating != float64(data.Review.EditedRating) {
		t.Fatal("republish altered past sales or review", shop)
	}
	final := map[string]json.RawMessage{}
	decode([]byte(snapshot(t)), &final)
	for _, key := range []string{"orders", "items", "history", "notices", "reviews"} {
		if !bytes.Equal(final[key], historical[key]) {
			t.Fatal("restock or republish changed historical", key)
		}
	}
	if !bytes.Equal(receivedBefore, call("friend", "GET", orderPath("received"), nil, 200)) || !bytes.Equal(cancelledBefore, call("member", "GET", orderPath("cancelled"), nil, 200)) {
		t.Fatal("historical order view changed")
	}
	stock("camera", 2)
	stock("adapter", 2)
	fanout("restock-republish", nil)
}
