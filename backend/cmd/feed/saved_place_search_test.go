package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/searchx"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"math/rand/v2"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestSavedPlaceScopedSearchIntegration(t *testing.T) {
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
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	prefix := "save88-" + uuid.NewString() + "-"
	defer db.Exec(context.Background(), "DELETE FROM places WHERE left(id,length($1))=$1", prefix)
	var ids [2]int64
	var tokens [3]string
	const secret = "saved-place-search-test"
	for i := range ids {
		name := fmt.Sprintf("save88_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", name+"-fixture", id, sid)
		tokens[i], e = authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	var ownerName string
	if e = db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", ids[0]).Scan(&ownerName); e != nil {
		t.Fatal(e)
	}
	secondSession := uuid.NewString()
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", ownerName+"-second-device", ids[0], secondSession)
	tokens[2], e = authx.Sign(secret, ids[0], ownerName, ownerName, secondSession)
	if e != nil {
		t.Fatal(e)
	}
	for _, row := range []struct{ id, name, kind, province, aliases string }{
		{"a", "Đà Lạt", "poi", "68", ""},
		{"b", "Đà Lạt", "poi", "68", ""},
		{"c", "Bảo tàng", "poi", "68", "Da Lat"},
		{"d", "100% _ literal", "area", "01", ""},
		{"e", "東京", "poi", "01", ""},
		{"f", "Lâm Đồng", "province", "68", ""},
		{"g", "Region only", "poi", "01", ""},
		{"h", "Missing region", "poi", "XX", "Da Lat"},
		{"i", "Other owner", "poi", "68", "Da Lat"},
	} {
		exec("INSERT INTO places(id,name,kind,province_code,latitude,longitude,aliases,source) VALUES($1,$2,$3,$4,21,105,$5,'fixture')", prefix+row.id, row.name, row.kind, row.province, row.aliases)
	}
	exec("INSERT INTO saved_custom_places(user_id,place_key,name) VALUES($1,$2,'Da Lat custom')", ids[0], prefix+"custom")
	srv := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	srv.mountPlaces(mux)
	const base = "/api/feed/places"
	req := func(actor int, method, path string, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("actor%d %s %s status=%d want=%d", actor, method, path, w.Code, status)
		}
		return w
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'catalog',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM places p WHERE left(id,length($1))=$1),
 'saved',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY user_id,place_id),'[]') FROM saved_places s WHERE user_id=ANY($2)),
 'custom',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY user_id,place_key),'[]') FROM saved_custom_places c WHERE user_id=ANY($2)))::text`, prefix, ids[:]).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	views := func() []string {
		t.Helper()
		return []string{
			req(0, "GET", base+"?saved=1&limit=80", 200).Body.String(),
			req(1, "GET", base+"?saved=1&limit=80", 200).Body.String(),
			req(2, "GET", base+"?saved=1&limit=80", 200).Body.String(),
		}
	}
	withFailure := func(change, row string, actor int, method string) {
		t.Helper()
		before, priorViews := snapshot(), views()
		name := fmt.Sprintf("saved_place_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture saved place commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON saved_places DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.user_id=%d AND %s.place_id='%sa') EXECUTE FUNCTION %s()", name, change, row, ids[0], row, prefix, name))
		defer exec("DROP TRIGGER " + name + " ON saved_places")
		req(actor, method, base+"/"+prefix+"a/save", 500)
		if snapshot() != before || !slices.Equal(views(), priorViews) {
			t.Fatal("failed saved-place operation changed durable data or device views")
		}
	}
	req(1, "PUT", base+"/"+prefix+"i/save", 204)
	withFailure("INSERT", "NEW", 0, "PUT")
	req(2, "PUT", base+"/"+prefix+"a/save", 204)
	saved := snapshot()
	req(0, "PUT", base+"/"+prefix+"a/save", 204)
	if snapshot() != saved {
		t.Fatal("repeated save changed existing durable timestamps")
	}
	for _, suffix := range []string{"a", "b", "c", "d", "e", "f", "g", "h"} {
		req(0, "PUT", base+"/"+prefix+suffix+"/save", 204)
	}
	req(0, "PUT", base+"/"+prefix+"a/save", 204)
	req(1, "PUT", base+"/"+prefix+"i/save", 204)
	assert := func(actor int, params string, want ...string) {
		t.Helper()
		w := req(actor, "GET", base+"?saved=1"+params, 200)
		if w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("cache policy changed")
		}
		var p []placeSummary
		if e = json.Unmarshal(w.Body.Bytes(), &p); e != nil {
			t.Fatal(e)
		}
		got := make([]string, len(p))
		for i, v := range p {
			if !v.Saved || !strings.HasPrefix(v.ID, prefix) || v.Source != "fixture" || v.Latitude != 21 || v.Longitude != 105 || v.Province == "" {
				t.Fatal("saved place scope or projection changed")
			}
			got[i] = strings.TrimPrefix(v.ID, prefix)
		}
		if !slices.Equal(got, want) {
			t.Fatalf("params %s: got %v want %v", params, got, want)
		}
	}
	assert(0, "&q="+url.QueryEscape("Da Lat"), "a", "b", "c")
	assert(0, "&q="+url.QueryEscape("  ĐÀ   LẠT ")+"&limit=1&offset=1", "b")
	assert(0, "&q="+url.QueryEscape("% _"), "d")
	assert(0, "&q="+url.QueryEscape("東京"), "e")
	assert(0, "&q="+url.QueryEscape("Hà Nội"), "d", "g", "e")
	assert(0, "&q="+url.QueryEscape("Lâm Đồng"), "f", "c", "a", "b")
	assert(0, "&province=68&q="+url.QueryEscape("Da Lat"), "a", "b", "c")
	assert(0, "&province=01&q="+url.QueryEscape("Da Lat"))
	assert(0, "&offset=8000")
	assert(1, "&q="+url.QueryEscape("Da Lat"), "i")
	// Exercise the actual saved-query planning boundary: 8 original saves,
	// 56 fillers, then one more. Filler rows cannot match these queries.
	exec(`INSERT INTO places(id,name,kind,province_code,latitude,longitude,source)
      SELECT $1||'fill'||i,'Filler '||i,'poi','01',21,105,'fixture' FROM generate_series(1,57)i`, prefix)
	exec(`INSERT INTO saved_places(user_id,place_id) SELECT $1,$2||'fill'||i FROM generate_series(1,56)i`, ids[0], prefix)
	assert(0, "&q="+url.QueryEscape("Da Lat"), "a", "b", "c")
	exec("INSERT INTO saved_places(user_id,place_id) VALUES($1,$2)", ids[0], prefix+"fill57")
	assert(0, "&q="+url.QueryEscape("Da Lat"), "a", "b", "c")
	assert(0, "&q="+url.QueryEscape("% _"), "d")
	assert(0, "&q="+url.QueryEscape("東京"), "e")

	req(1, "DELETE", base+"/"+prefix+"a/save", 204)
	assert(0, "&q="+url.QueryEscape("Da Lat"), "a", "b", "c")
	withFailure("DELETE", "OLD", 0, "DELETE")
	assert(2, "&q="+url.QueryEscape("Da Lat"), "a", "b", "c")
	req(2, "DELETE", base+"/"+prefix+"a/save", 204)
	deleted := snapshot()
	req(0, "DELETE", base+"/"+prefix+"a/save", 204)
	if snapshot() != deleted {
		t.Fatal("repeated delete changed unrelated saved rows")
	}
	assert(0, "&q="+url.QueryEscape("Da Lat"), "b", "c")
	assert(2, "&q="+url.QueryEscape("Da Lat"), "b", "c")
	assert(1, "&q="+url.QueryEscape("Da Lat"), "i")
	exec("DELETE FROM places WHERE id=$1", prefix+"b")
	assert(0, "&q="+url.QueryEscape("Da Lat"), "c")
	for _, q := range []string{"saved=0", "saved=1&limit=81", "saved=1&offset=8001", "saved=1&province=00", "saved=1&q=" + strings.Repeat("x", 101), "saved=1&sort=discover"} {
		req(0, "GET", base+"?"+q, 400)
	}
}

// Compare the literal regex prefilter with the previous translate(lower())+strpos
// predicate on PostgreSQL itself, including escaping and case-fold boundaries.
func TestSavedPlaceFoldPatternIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	var hs, qs []string
	add := func(h, q string) {
		if q != "" {
			hs = append(hs, h)
			qs = append(qs, q)
		}
	}
	from, to := []rune(searchx.From), []rune(searchx.To)
	if len(from) != len(to) {
		t.Fatal("fold mapping mismatch")
	}
	for i, r := range from {
		for _, pair := range [][2]string{{"prefix" + string(r) + "suffix", string(to[i])}, {"prefix" + string(to[i]) + "suffix", string(r)}, {string(r) + ".[]", string(to[i]) + ".[]"}, {string(r) + "x", string(to[i]) + "y"}} {
			add(pair[0], pair[1])
		}
	}
	literals := []string{"%", "_", "% _", ".", "*", "+", "?", "(", ")", "[", "]", "{", "}", "^", "$", "|", "\\", "\\d", "a.b", "x[ab]", "[[:alpha:]]", "東京", "河内", "한글", "Straße", "ẞ", "İ", "ı", "Σ", "ς", "é", "e\u0301", "🧳", "👩‍🚀", "a\nb", "a\tb", "O’Reilly", "x-y"}
	for _, q := range literals {
		add("prefix "+q+" suffix", q)
		add("unrelated abc 123", q)
		add(q+q, q)
	}
	rng := rand.New(rand.NewPCG(88, 20261226))
	alphabet := []rune("aAbB012 []%_^$.*+?|(){}\\東京한글ßΣé\u0301🧳")
	alphabet = append(alphabet, from...)
	for n := 0; n < 2500; n++ {
		h := make([]rune, 1+rng.IntN(32))
		for i := range h {
			h[i] = alphabet[rng.IntN(len(alphabet))]
		}
		var q []rune
		if n%2 == 0 {
			i := rng.IntN(len(h))
			j := i + 1 + rng.IntN(len(h)-i)
			q = append(q, h[i:j]...)
		} else {
			q = make([]rune, 1+rng.IntN(12))
			for i := range q {
				q[i] = alphabet[rng.IntN(len(alphabet))]
			}
		}
		add(string(h), string(q))
	}
	// Each test case uses the same SQL pattern builder as the handler but
	// compares its truth value against the old string-fold implementation.
	query := `SELECT count(*) FROM unnest($1::text[],$2::text[]) AS t(hay,needle)
 CROSS JOIN LATERAL (WITH ` + searchx.LiteralFoldPatternCTEs("t.needle") + ` SELECT pattern FROM search_pattern) p
 WHERE (strpos(` + searchx.FoldSQL("t.hay") + `,` + searchx.FoldSQL("t.needle") + `)>0)
 IS DISTINCT FROM ((lower(t.hay) COLLATE "C") ~ p.pattern)`
	var mismatches int
	if e = db.QueryRow(ctx, query, hs, qs).Scan(&mismatches); e != nil {
		t.Fatal(e)
	}
	if mismatches != 0 {
		t.Fatalf("%d of %d literal fold cases differ", mismatches, len(hs))
	}
	t.Logf("%d PostgreSQL literal fold comparisons", len(hs))
}
