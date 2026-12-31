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
	"net/url"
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
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)
		if n, e := rdb.Exists(ctx, active, revoked).Result(); e != nil || n != 0 {
			t.Fatal("fixture session cache unavailable", e)
		}
		defer func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if e := rdb.Del(c, active, revoked).Err(); e != nil {
				t.Error(e)
				return
			}
			if n, e := rdb.Exists(c, active, revoked).Result(); e != nil || n != 0 {
				t.Error("fixture session keys remain", e)
			}
		}()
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
	call := func(actor int, query string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("GET", "/api/marketplace/cart"+query, nil).WithContext(ctx)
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
		w := call(actor, "")
		if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" || !bytes.Equal(bytes.TrimSpace(w.Body.Bytes()), want) {
			t.Fatalf("cart mismatch actor=%d HTTP%d length=%d want=%d", actor, w.Code, w.Body.Len(), len(want))
		}
		if strings.Contains(w.Body.String(), "private-cart-fixture") || strings.Contains(w.Body.String(), "private-second") || strings.Contains(w.Body.String(), "example.invalid/private-cart") {
			t.Fatal("raw storage data leaked")
		}
	}
	comparePages := func(actor, limit int, want []marketCartLine) {
		t.Helper()
		seen := map[int64]bool{}
		cursor := ""
		for start := 0; ; start += limit {
			query := fmt.Sprintf("?limit=%d", limit)
			if cursor != "" {
				query += "&cursor=" + url.QueryEscape(cursor)
			}
			w := call(actor, query)
			if w.Code != 200 || w.Header().Get("Cache-Control") != "private, no-store" {
				t.Fatalf("page actor=%d start=%d HTTP%d", actor, start, w.Code)
			}
			var page struct {
				Items      []marketCartLine
				NextCursor json.RawMessage
			}
			if err := json.Unmarshal(w.Body.Bytes(), &page); err != nil || page.Items == nil || page.NextCursor == nil {
				t.Fatalf("invalid page start=%d: %v", start, err)
			}
			end := min(start+limit, len(want))
			expected := want[start:end]
			if expected == nil {
				expected = []marketCartLine{}
			}
			expectedJSON, err := json.Marshal(expected)
			actualJSON, actualErr := json.Marshal(page.Items)
			if err != nil || actualErr != nil || !bytes.Equal(expectedJSON, actualJSON) {
				t.Fatalf("cart page mismatch start=%d got=%d want=%d", start, len(page.Items), len(expected))
			}
			for _, line := range page.Items {
				if seen[line.ID] {
					t.Fatal("duplicate cart product", line.ID)
				}
				seen[line.ID] = true
			}
			if end == len(want) {
				if string(page.NextCursor) != "null" || len(seen) != len(want) {
					t.Fatal("incorrect terminal cart page")
				}
				break
			}
			var next string
			if err := json.Unmarshal(page.NextCursor, &next); err != nil || next == "" || next == cursor {
				t.Fatalf("invalid next page cursor at %d", start)
			}
			cursor = next
		}
	}
	blocked := map[int]bool{}
	denseItems := func() []marketCartLine {
		want := []marketCartLine{}
		for i := n - 1; i >= 0; i-- {
			x := entries[i]
			if !x.removed && !blocked[x.seller] {
				want = append(want, x.line)
			}
		}
		return want
	}
	checkDense := func() {
		t.Helper()
		want := denseItems()
		compare(0, want[:min(len(want), 200)])
	}
	checkDense()
	// Preserve the legacy unique-timestamp case, then group consecutive IDs
	// into identical timestamps. The reverse insertion order is unchanged.
	for i := 0; i < n; i++ {
		exec("UPDATE market_cart_items SET updated_at='2021-05-01T00:00:00Z'::timestamptz+$3::int*interval '1 microsecond' WHERE buyer_id=$1 AND product_id=$2", buyer, entries[i].line.ID, i/5)
	}
	checkDense()
	wantDense := denseItems()
	if len(wantDense) <= 200 {
		t.Fatal("fixture must exceed legacy capacity")
	}
	comparePages(0, 37, wantDense)
	comparePages(0, 200, wantDense)
	// Versioned reads must identify one logical cart across all pages.
	type versionedPage struct {
		Items       []marketCartLine
		NextCursor  *string
		CartVersion string
	}
	readVersion := func(actor int, cursor string) versionedPage {
		t.Helper()
		query := "?limit=200&versioned=1"
		if cursor != "" {
			query += "&cursor=" + url.QueryEscape(cursor)
		}
		w := call(actor, query)
		var page versionedPage
		if err := json.Unmarshal(w.Body.Bytes(), &page); w.Code != 200 || err != nil || len(page.CartVersion) != 64 || page.Items == nil {
			t.Fatalf("versioned cart HTTP%d: %v", w.Code, err)
		}
		return page
	}
	versionedFirst := readVersion(0, "")
	if versionedFirst.NextCursor == nil {
		t.Fatal("expected a next page")
	}
	all := append([]marketCartLine{}, versionedFirst.Items...)
	for page := versionedFirst; page.NextCursor != nil; {
		page = readVersion(0, *page.NextCursor)
		if page.CartVersion != versionedFirst.CartVersion {
			t.Fatal("stable cart changed version")
		}
		all = append(all, page.Items...)
	}
	wantJSON, _ := json.Marshal(wantDense)
	gotJSON, _ := json.Marshal(all)
	if !bytes.Equal(gotJSON, wantJSON) {
		t.Fatal("versioned pages differ from stable cart")
	}
	if empty := readVersion(2, ""); len(empty.Items) != 0 || empty.NextCursor != nil {
		t.Fatal("invalid empty versioned cart")
	}
	if w := call(0, "?limit=200"); strings.Contains(w.Body.String(), "\"cartVersion\"") {
		t.Fatal("legacy paginated response changed shape")
	}
	// A second ordinary session changes the same buyer's cart between reads.
	secondSession := uuid.NewString()
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", names[0]+"-second-fixture", buyer, secondSession)
	secondToken, err := authx.Sign(secret, buyer, names[0], names[0], secondSession)
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if err := rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", buyer, secondSession),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", buyer, secondSession)).Err(); err != nil {
			t.Error(err)
		}
	}()
	secondWrite := func(method string, quantity int) {
		t.Helper()
		r := httptest.NewRequest(method, fmt.Sprintf("/api/marketplace/cart/%d", entries[1].line.ID), strings.NewReader(fmt.Sprintf("{\"quantity\":%d}", quantity))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+secondToken)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != 204 {
			t.Fatalf("second session cart %s HTTP%d", method, w.Code)
		}
	}
	secondWrite("PUT", 1)
	changedPage := readVersion(0, *versionedFirst.NextCursor)
	if changedPage.CartVersion == versionedFirst.CartVersion {
		t.Fatal("quantity change did not update cart version")
	}
	updated := readVersion(0, "")
	if updated.CartVersion != changedPage.CartVersion || updated.Items[0].ID != entries[1].line.ID || updated.Items[0].Quantity != 1 {
		t.Fatal("fresh versioned cart does not reflect second device")
	}
	secondWrite("DELETE", 0)
	deleted := readVersion(0, "")
	if deleted.CartVersion == updated.CartVersion {
		t.Fatal("cart removal did not update version")
	}
	secondWrite("PUT", 1)
	inserted := readVersion(0, "")
	if inserted.CartVersion == deleted.CartVersion {
		t.Fatal("cart insertion did not update version")
	}
	exec("UPDATE market_cart_items SET quantity=$3,updated_at='2021-05-01T00:00:00Z'::timestamptz WHERE buyer_id=$1 AND product_id=$2", buyer, entries[1].line.ID, entries[1].line.Quantity)
	if restored := readVersion(0, ""); restored.CartVersion != versionedFirst.CartVersion {
		t.Fatal("restored cart changed version")
	}
	exec("UPDATE market_products SET price_amount=price_amount+1 WHERE id=$1", entries[1].line.ID)
	if repriced := readVersion(0, ""); repriced.CartVersion == versionedFirst.CartVersion {
		t.Fatal("price change did not update version")
	}
	exec("UPDATE market_products SET price_amount=price_amount-1 WHERE id=$1", entries[1].line.ID)
	small := []marketCartLine{}
	for _, i := range []int{3, 2, 1} {
		x := entries[i].line
		x.Quantity = 9
		small = append(small, x)
	}
	compare(1, small)
	compare(2, nil)
	comparePages(1, 1, small)
	comparePages(1, 3, small)
	comparePages(2, 37, nil)
	for _, query := range []string{"?limit=0", "?limit=201", "?limit=abc", "?limit=", "?cursor=invalid", "?cursor=", "?cursor=2021-05-01T00%3A00%3A00Z%2F0"} {
		if w := call(0, query); w.Code != 400 {
			t.Fatalf("invalid pagination %s HTTP%d", query, w.Code)
		}
	}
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
	comparePages(0, 37, denseItems())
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

	// Exercise writes with the sparse cart, retaining the dense buyer's rows.
	mutate := func(actor int, method string, id int64, body string, status int) {
		t.Helper()
		r := httptest.NewRequest(method, fmt.Sprintf("/api/marketplace/cart/%d", id), strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("cart %s actor=%d HTTP%d want%d", method, actor, w.Code, status)
		}
	}
	snapshot := func(includeSparse bool) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'cart',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY buyer_id,product_id),'[]') FROM market_cart_items c WHERE buyer_id=ANY($1::bigint[]) AND ($2 OR buyer_id<>$3)),
 'products',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM market_products p WHERE seller_id=ANY($1::bigint[])),
 'orders',(SELECT COALESCE(jsonb_agg(to_jsonb(o) ORDER BY id),'[]') FROM market_orders o WHERE buyer_id=ANY($1::bigint[])))::text`, ids[:], includeSparse, sparse).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(event, row, method string, id int64, body string) {
		t.Helper()
		before := snapshot(true)
		name := fmt.Sprintf("fixture_cart_commit_%d", sparse)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture cart commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON market_cart_items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.buyer_id=%d AND %s.product_id=%d) EXECUTE FUNCTION %s()", name, event, row, sparse, row, id, name))
		defer exec("DROP TRIGGER " + name + " ON market_cart_items")
		mutate(1, method, id, body, 500)
		if snapshot(true) != before {
			t.Fatalf("cart %s commit failure changed durable rows", event)
		}
	}
	newID, existingID := entries[4].line.ID, entries[3].line.ID
	beforeNonSparse := snapshot(false)
	failCommit("INSERT", "NEW", "PUT", newID, `{"quantity":2}`)
	compare(1, small)
	mutate(1, "PUT", newID, `{"quantity":2}`, 204)
	added := entries[4].line
	added.Quantity = 2
	small = append([]marketCartLine{added}, small...)
	compare(1, small)
	failCommit("UPDATE", "NEW", "PUT", existingID, `{"quantity":1}`)
	compare(1, small)
	mutate(1, "PUT", existingID, `{"quantity":1}`, 204)
	changed := small[1]
	changed.Quantity = 1
	small[0], small[1] = changed, added
	compare(1, small)
	failCommit("DELETE", "OLD", "DELETE", existingID, "")
	compare(1, small)
	beforeOther := snapshot(true)
	mutate(2, "DELETE", existingID, "", 204)
	if snapshot(true) != beforeOther {
		t.Fatal("unrelated buyer changed another cart")
	}
	mutate(1, "DELETE", existingID, "", 204)
	mutate(1, "DELETE", existingID, "", 204)
	small = small[1:]
	compare(1, small)
	compare(2, nil)
	if snapshot(false) != beforeNonSparse {
		t.Fatal("successful cart mutations changed another cart, products or orders")
	}
	checkDense()
}
