package main

import (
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
	"chatnet/internal/database"
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMarketProductFilterErrors(t *testing.T) {
	srv := &server{}
	for _, values := range []url.Values{
		{"category": {"cars"}, "minPrice": {"not-a-price"}},
		{"q": {strings.Repeat("\u1ec5", 121)}},
		{"city": {"123"}},
		{"condition": {"excellent"}},
	} {
		req := httptest.NewRequest(http.MethodGet, "/api/marketplace/products?"+values.Encode(), nil)
		rec := httptest.NewRecorder()
		srv.marketListProducts(rec, req, false)
		var body map[string]string
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != 400 || body["error"] != "invalid product filters" {
			t.Fatalf("status=%d body=%s, decode=%v", rec.Code, rec.Body.String(), err)
		}
	}
}

func TestMarketFiltersIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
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
	var users [3]int64
	names := [3]string{}
	for i := range users {
		names[i] = fmt.Sprintf("market_filter_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
	}
	const secret = "market-filters-fixture"
	token, e := authx.Sign(secret, users[1], names[1], names[1])
	if e != nil {
		t.Fatal(e)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	h := authx.Middleware(secret, http.HandlerFunc(s.marketProducts))
	req := func(q string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/marketplace/products"+q, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s got %d want %d: %s", q, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	insert := func(owner, price int64, city, district, condition, category, status string, removed bool) int64 {
		t.Helper()
		var id int64
		if e := db.QueryRow(ctx, `INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status,city,district,item_condition,category,moderation_removed_at)
 VALUES($1,'market filter fixture','filter fixture',$2,'VND',5,$3,$4,$5,$6,$7,CASE WHEN $8 THEN NOW() END) RETURNING id`, owner, price, status, city, district, condition, category, removed).Scan(&id); e != nil {
			t.Fatal(e)
		}
		return id
	}
	city, district := "Hồ Chí Minh", "Quận 1"
	low := insert(users[0], 50, city, district, "new", "electronics", "published", false)
	a := insert(users[0], 100, city, district, "new", "electronics", "published", false)
	b := insert(users[0], 100, city, district, "new", "electronics", "published", false)
	c := insert(users[0], 100, city, district, "new", "electronics", "published", false)
	high := insert(users[0], 150, city, district, "new", "electronics", "published", false)
	insert(users[0], 100, "Hà Nội", district, "new", "electronics", "published", false)
	insert(users[0], 100, city, "Quận 2", "new", "electronics", "published", false)
	insert(users[0], 100, city, district, "used", "electronics", "published", false)
	insert(users[0], 100, city, district, "new", "home", "published", false)
	insert(users[0], 100, city, district, "new", "electronics", "archived", false)
	insert(users[0], 100, city, district, "new", "electronics", "published", true)
	insert(users[2], 100, city, district, "new", "electronics", "published", false)
	if _, e = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[2], users[1]); e != nil {
		t.Fatal(e)
	}
	// Older clients get exactly the old response shape and descending ID cursor.
	legacy := req("?q=market%20filter%20fixture&limit=2", 200)
	var fields map[string]json.RawMessage
	if e = json.Unmarshal(legacy, &fields); e != nil || len(fields) != 1 || fields["products"] == nil {
		t.Fatal("legacy shape", string(legacy), e)
	}
	type page struct {
		Products                    []marketProduct
		NextBefore, NextBeforePrice *int64
	}
	list := func(q string) page {
		t.Helper()
		var v page
		if e = json.Unmarshal(req(q, 200), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	check := func(v page, want ...int64) {
		t.Helper()
		if len(v.Products) != len(want) {
			t.Fatalf("got %v want %v", v.Products, want)
		}
		for i, id := range want {
			if v.Products[i].ID != id {
				t.Fatal("order", i, v.Products[i].ID, id)
			}
		}
	}
	base := "?q=market%20filter%20fixture&category=electronics&city=ho%20chi%20minh&district=quan%201&condition=new"
	asc := base + "&sort=price_asc&minPrice=50&maxPrice=150&limit=2"
	first := list(asc)
	check(first, low, c)
	if first.NextBefore == nil || first.NextBeforePrice == nil || *first.NextBefore != c || *first.NextBeforePrice != 100 {
		t.Fatal("cursor", first)
	}
	// New equal-price rows before the cursor must not repeat previously returned rows.
	insert(users[0], 100, city, district, "new", "electronics", "published", false)
	next := list(asc + fmt.Sprintf("&before=%d&beforePrice=%d", *first.NextBefore, *first.NextBeforePrice))
	check(next, b, a)
	last := list(asc + fmt.Sprintf("&before=%d&beforePrice=%d", *next.NextBefore, *next.NextBeforePrice))
	check(last, high)
	if last.NextBefore != nil || last.NextBeforePrice != nil {
		t.Fatal("end cursor", last)
	}
	desc := base + "&sort=price_desc&minPrice=100&maxPrice=150&limit=2"
	d1 := list(desc)
	if len(d1.Products) != 2 || d1.Products[0].ID != high || d1.Products[1].PriceAmount != 100 {
		t.Fatal(d1)
	}
	d2 := list(desc + fmt.Sprintf("&before=%d&beforePrice=%d", *d1.NextBefore, *d1.NextBeforePrice))
	check(d2, c, b)
	d3 := list(desc + fmt.Sprintf("&before=%d&beforePrice=%d", *d2.NextBefore, *d2.NextBeforePrice))
	check(d3, a)
	accented := "?q=market%20filter%20fixture&category=electronics&condition=new&city=" + url.QueryEscape(city) + "&district=" + url.QueryEscape(district) + "&minPrice=150&maxPrice=150"
	check(list(accented), high)
	for _, invalid := range []string{"?minPrice=200&maxPrice=100", "?minPrice=-1", "?maxPrice=1.5", "?sort=price_asc&before=2", "?sort=price_desc&beforePrice=100", "?beforePrice=100", "?sort=unknown", "?condition=bad", "?city=12.34", "?minPrice=9223372036854775808"} {
		req(invalid, 400)
	}

	// Literal query characters are not wildcards, and the original concat order and
	// accent folding still apply to the boundary between title and description.
	needle := "Nguyễn fixture [%_]\\ 🙂"
	literal := insert(users[0], 200, city, district, "new", "electronics", "published", false)
	decoy := insert(users[0], 200, city, district, "new", "electronics", "published", false)
	hidden := insert(users[2], 200, city, district, "new", "electronics", "published", false)
	draft := insert(users[1], 200, city, district, "new", "electronics", "draft", false)
	removed := insert(users[1], 200, city, district, "new", "electronics", "published", true)
	if _, e = db.Exec(ctx, "UPDATE market_products SET title='Nguyễn fixture',description=$2 WHERE id=ANY($1::bigint[])", []int64{literal, hidden, draft, removed}, "[%_]\\ 🙂"); e != nil {
		t.Fatal(e)
	}
	if _, e = db.Exec(ctx, "UPDATE market_products SET title='Nguyễn fixture',description='Xxy 🙂' WHERE id=$1", decoy); e != nil {
		t.Fatal(e)
	}
	// Ensure the public list excludes the block, draft and moderation removal.
	check(list("?q="+url.QueryEscape(needle)), literal)
	check(list("?q="+url.QueryEscape("NGUYEN FIXTURE [%_]\\ 🙂")), literal)
	check(list("?q=" + url.QueryEscape(needle) + "&city=ho%20chi"))
	check(list("?q="+url.QueryEscape(needle)+"&city=ho%20chi%20minh&minPrice=200&maxPrice=200"), literal)
	// Reverse the block direction and verify the same public result.
	if _, e = db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", users[2], users[1]); e != nil {
		t.Fatal(e)
	}
	if _, e = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[1], users[2]); e != nil {
		t.Fatal(e)
	}
	check(list("?q="+url.QueryEscape(needle)), literal)
	// Owners retain access to drafts/moderated products, with the latter reported as archived.
	mine := authx.Middleware(secret, http.HandlerFunc(s.marketProductsMine))
	r := httptest.NewRequest("GET", "/api/marketplace/products/mine?q="+url.QueryEscape(needle), nil).WithContext(ctx)
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	mine.ServeHTTP(w, r)
	var own page
	if w.Code != 200 {
		t.Fatal(w.Code, w.Body.String())
	}
	if e = json.Unmarshal(w.Body.Bytes(), &own); e != nil {
		t.Fatal(e)
	}
	check(own, removed, draft)
	if own.Products[0].Status != "archived" || own.Products[1].Status != "draft" {
		t.Fatal(own.Products)
	}
	long := strings.Repeat("à", 120)
	longID := insert(users[0], 200, city, district, "new", "electronics", "published", false)
	if _, e = db.Exec(ctx, "UPDATE market_products SET title=$2 WHERE id=$1", longID, long); e != nil {
		t.Fatal(e)
	}
	check(list("?q="+url.QueryEscape(strings.Repeat("a", 120))), longID)
	req("?q="+url.QueryEscape(strings.Repeat("a", 121)), 400)
	req("?q="+url.QueryEscape("x\x00y"), 400)

	t.Run("precise_int64_price_cursors", func(t *testing.T) {
		prices := []int64{1, 9007199254740991, 9007199254740992, 9007199254740993, 9007199254740993, math.MaxInt64}
		var products []int64
		wantPrice := map[int64]int64{}
		for _, price := range prices {
			id := insert(users[0], price, city, district, "new", "esim_tickets", "published", false)
			products = append(products, id)
			wantPrice[id] = price
			if _, err := db.Exec(ctx, "UPDATE market_products SET title='Large integer travel ticket fixture' WHERE id=$1", id); err != nil {
				t.Fatal(err)
			}
		}
		snapshot := func() string {
			t.Helper()
			var rows string
			if err := db.QueryRow(ctx, "SELECT jsonb_agg(to_jsonb(p) ORDER BY id)::text FROM market_products p WHERE id=ANY($1::bigint[])", products).Scan(&rows); err != nil {
				t.Fatal(err)
			}
			return rows
		}
		before := snapshot()
		path := "?category=esim_tickets&q=large+integer+travel+ticket+fixture"
		for _, tc := range []struct {
			sort string
			want []int64
		}{
			{"price_asc", []int64{products[0], products[1], products[2], products[4], products[3], products[5]}},
			{"price_desc", []int64{products[5], products[4], products[3], products[2], products[1], products[0]}},
		} {
			query := path + "&sort=" + tc.sort + "&minPrice=0&maxPrice=9223372036854775807&limit=2"
			cursor := ""
			for offset := 0; offset < len(tc.want); offset += 2 {
				p := list(query + cursor)
				check(p, tc.want[offset:offset+2]...)
				for _, item := range p.Products {
					if item.PriceAmount != wantPrice[item.ID] || item.PriceUnit != "VND" {
						t.Fatalf("precision lost for product %d", item.ID)
					}
				}
				lastID := tc.want[offset+1]
				if offset+2 < len(tc.want) {
					if p.NextBefore == nil || p.NextBeforePrice == nil || *p.NextBefore != lastID || *p.NextBeforePrice != wantPrice[lastID] {
						t.Fatal("price cursor rounded or mismatched")
					}
					cursor = fmt.Sprintf("&before=%d&beforePrice=%d", *p.NextBefore, *p.NextBeforePrice)
				} else if p.NextBefore != nil || p.NextBeforePrice != nil {
					t.Fatal("unexpected terminal price cursor")
				}
			}
		}
		check(list(path+"&minPrice=9007199254740993&maxPrice=9007199254740993"), products[4], products[3])
		check(list(path+"&minPrice=9223372036854775807&maxPrice=9223372036854775807"), products[5])
		check(list(path + "&maxPrice=0"))
		if snapshot() != before {
			t.Fatal("price filtering changed stored products")
		}
	})
	// An isolated synthetic catalog exercises representative SQL and records its plan.
	// No production catalog or customer data is read.
	if _, e = db.Exec(ctx, `INSERT INTO market_products(seller_id,title,description,price_amount,price_unit,stock,status,city,district,item_condition,category)
 SELECT $1,'plan fixture','synthetic',100+(i%100),'VND',1,'published',CASE WHEN i%2=0 THEN 'Hồ Chí Minh' ELSE 'Hà Nội' END,'Quận 1','new','electronics' FROM generate_series(1,5000)i`, users[0]); e != nil {
		t.Fatal(e)
	}
	if _, e = db.Exec(ctx, "ANALYZE market_products"); e != nil {
		t.Fatal(e)
	}
	query := `EXPLAIN (ANALYZE,BUFFERS) ` + marketProductSelect + ` WHERE p.status='published' AND p.moderation_removed_at IS NULL
 AND ` + marketNotBlockedSQL + ` AND p.category='electronics' AND ` + searchx.FoldSQL("p.city") + `=` + searchx.FoldSQL("$1") + ` AND p.price_amount BETWEEN 100 AND 150
 ORDER BY p.price_amount ASC,p.id DESC LIMIT 31`
	rows, e := db.Query(ctx, query, "ho chi minh", users[1])
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	var plan []string
	for rows.Next() {
		var line string
		if e = rows.Scan(&line); e != nil {
			t.Fatal(e)
		}
		plan = append(plan, line)
		t.Log("MARKET_PLAN", line)
	}
	if e = rows.Err(); e != nil || !strings.Contains(strings.Join(plan, "\n"), "Execution Time:") {
		t.Fatal("missing plan", e)
	}
}
