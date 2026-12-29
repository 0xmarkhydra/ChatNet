package main

import (
	"context"
	"encoding/json"
	"fmt"
	"math/rand"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// Keep the previous independent predicate and order as the SQL oracle.
var userSearchBaselineSQL61 = `
		SELECT id,username,display_name,show_online_status
		FROM users
		WHERE id<>$1
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b
		    WHERE (b.blocker_id=$1 AND b.blocked_id=users.id)
		       OR (b.blocker_id=users.id AND b.blocked_id=$1)
		  )
		  AND (
			(searchable_by_username AND strpos(` + searchx.FoldSQL("username") + `, ` + searchx.FoldSQL("$2") + `)>0)
			OR (searchable_by_email AND lower(email)=$2)
			OR (searchable_by_name AND strpos(` + searchx.FoldSQL("display_name") + `, ` + searchx.FoldSQL("$2") + `)>0)
		  )
		ORDER BY
		  CASE
			WHEN searchable_by_username AND lower(username)=$2 THEN 0
			WHEN searchable_by_email AND lower(email)=$2 THEN 1
			WHEN searchable_by_username AND strpos(` + searchx.FoldSQL("username") + `, ` + searchx.FoldSQL("$2") + `)=1 THEN 2
			WHEN searchable_by_username AND strpos(` + searchx.FoldSQL("username") + `, ` + searchx.FoldSQL("$2") + `)>0 THEN 3
			WHEN searchable_by_name AND strpos(` + searchx.FoldSQL("display_name") + `, ` + searchx.FoldSQL("$2") + `)=1 THEN 4
			ELSE 5
		  END,
		  username ASC
		LIMIT 20`

func TestUserSearchRankParityIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable test database required")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { _ = rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	prefix := fmt.Sprintf("rank61_%d_", time.Now().UnixNano())
	needle := prefix + "a"
	var ids []int64
	t.Cleanup(func() {
		for part := range slices.Chunk(ids, 100) {
			if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", part); e != nil {
				t.Error(e)
			}
		}
	})
	add := func(user, email, name string, byUser, byEmail, byName bool) int64 {
		t.Helper()
		var id int64
		if e := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name,searchable_by_username,searchable_by_email,searchable_by_name,show_online_status)
 VALUES($1,$2,'!',$3,$4,$5,$6,false) RETURNING id`, email, user, name, byUser, byEmail, byName).Scan(&id); e != nil {
			t.Fatal(e)
		}
		ids = append(ids, id)
		return id
	}
	viewer := add(prefix+"viewer", prefix+"viewer@example.invalid", needle, true, true, true)
	exact := add(needle, prefix+"exact@example.invalid", "Exact", true, true, true)
	// Folded username prefix, username substring, folded display-name prefix
	// and display-name substring. Lexically earlier names cannot beat a higher rank.
	userPrefix := add(prefix+"á_tail", prefix+"prefix@example.invalid", "Prefix", true, false, false)
	userInside := add("z_"+prefix+"Ả_tail", prefix+"inside@example.invalid", "Inside", true, false, false)
	namePrefix := add("aa_"+prefix+"n", prefix+"np@example.invalid", prefix+"À name", false, false, true)
	nameInside := add("ab_"+prefix+"n", prefix+"ni@example.invalid", "inside "+prefix+"à name", false, false, true)
	emailOnly := add(prefix+"email", prefix+"only@example.invalid", prefix+"email", false, true, false)
	add(prefix+"hidden", prefix+"hidden@example.invalid", needle, false, false, false)
	for i := 0; i < 2; i++ {
		id := add(fmt.Sprintf("%sá_block%d", prefix, i), fmt.Sprintf("%sblock%d@example.invalid", prefix, i), needle, true, true, true)
		a, b := viewer, id
		if i == 1 {
			a, b = b, a
		}
		if _, e := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", a, b); e != nil {
			t.Fatal(e)
		}
	}
	if _, e := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'pending')", viewer, userInside); e != nil {
		t.Fatal(e)
	}
	for i := 0; i < 23; i++ {
		add(fmt.Sprintf("zz_%s%02d", prefix, i), fmt.Sprintf("%sfill%d@example.invalid", prefix, i), needle+" suffix", false, false, true)
	}
	// Exercise every mapping source, plus decomposed accents, punctuation,
	// emoji, CJK and Unicode lower-case behavior in both planner modes.
	for i, r := range []rune(searchx.From) {
		add(fmt.Sprintf("%schar_%03d", prefix, i), fmt.Sprintf("%schar%d@example.invalid", prefix, i), fmt.Sprintf("%s%c 旅🙂", prefix, r), true, false, true)
	}
	add(prefix+"decomposed", prefix+"decomposed@example.invalid", "Đa\u0300 Na\u0306\u0303ng "+prefix, false, false, true)
	add(prefix+"unicode", prefix+"unicode@example.invalid", "İ I ı Σ 旅行 🙂 "+prefix, false, false, true)
	add(prefix+"literal%_", prefix+"literal@example.invalid", prefix+"%_ literal", true, false, true)

	type result struct {
		ID                    int64
		Username, DisplayName string
		Online                bool
	}
	sqlRows := func(tx pgx.Tx, query, q string) []result {
		t.Helper()
		r, e := tx.Query(ctx, query, viewer, q)
		if e != nil {
			t.Fatal(e)
		}
		out, e := pgx.CollectRows(r, func(row pgx.CollectableRow) (result, error) {
			var x result
			e := row.Scan(&x.ID, &x.Username, &x.DisplayName, &x.Online)
			return x, e
		})
		if e != nil {
			t.Fatal(e)
		}
		return out
	}
	queries := []string{needle, prefix + "á", prefix + "Ả", prefix + "only@example.invalid", prefix + "email", prefix + "%_", prefix + "literal%", prefix + "char_", prefix, "đà nẵng", "đa\u0300", "i", "İ", "ı", "Σ", "旅行", "🙂", "%", "_", "nothing-rank61-" + prefix}
	for _, v := range []string{"àáảãạăằắẳẵặâầấẩẫậ", "èéẻẽẹêềếểễệ", "ìíỉĩị", "òóỏõọôồốổỗộơờớởỡợ", "ùúủũụưừứửữự", "ỳýỷỹỵ", "đ", "aeiouyd"} {
		queries = append(queries, prefix+v, prefix+string([]rune(v)[0]))
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	for _, mode := range []string{"force_custom_plan", "force_generic_plan"} {
		if _, err = tx.Exec(ctx, "SET LOCAL plan_cache_mode="+mode); err != nil {
			t.Fatal(err)
		}
		for _, q := range queries {
			q = strings.ToLower(q)
			want, got := sqlRows(tx, userSearchBaselineSQL61, q), sqlRows(tx, userSearchSQL, q)
			if !slices.Equal(want, got) {
				t.Fatalf("%s %q: got %+v want %+v", mode, q, got, want)
			}
		}
	}
	// The exact username wins, folded prefix precedes substring, and name
	// matches are later. Check independent examples in addition to the oracle.
	want := sqlRows(tx, userSearchSQL, needle)
	if len(want) != 20 || want[0].ID != exact || want[1].ID != userPrefix || want[2].ID != userInside {
		t.Fatalf("ranking/limit: %+v", want)
	}
	for _, r := range want {
		if r.ID == nameInside {
			t.Fatal("lower-ranked substring beat a full prefix page")
		}
	}
	if !slices.ContainsFunc(want, func(r result) bool { return r.ID == namePrefix }) {
		t.Fatal("name prefix lost")
	}
	gotEmail := sqlRows(tx, userSearchSQL, prefix+"only@example.invalid")
	if len(gotEmail) != 1 || gotEmail[0].ID != emailOnly {
		t.Fatalf("email-only: %+v", gotEmail)
	}
	if err = tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}

	secret := "user-search-rank-fixture"
	token, err := authx.Sign(secret, viewer, prefix+"viewer", "Viewer")
	if err != nil {
		t.Fatal(err)
	}
	h := authx.Middleware(secret, http.HandlerFunc((&server{db: db, redis: rdb}).searchUsers))
	for _, q := range []string{"  @" + strings.ToUpper(needle) + "  ", prefix + "only@example.invalid", "@", " ", "@" + strings.Repeat("a", 254), strings.Repeat("a[", 127), strings.Repeat("ế", 84), strings.Repeat("ế", 86)} {
		r := httptest.NewRequest("GET", "/api/users/search?q="+url.QueryEscape(q), nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		normalized := strings.TrimPrefix(strings.ToLower(strings.TrimSpace(q)), "@")
		if len(normalized) > 254 {
			if w.Code != 400 {
				t.Fatalf("byte cap %d", w.Code)
			}
			continue
		}
		if w.Code != 200 {
			t.Fatalf("HTTP %d %s", w.Code, w.Body.String())
		}
		var items []result
		if e := json.Unmarshal(w.Body.Bytes(), &items); e != nil {
			t.Fatal(e)
		}
		switch normalized {
		case "":
			if len(items) != 0 {
				t.Fatal("empty query returned data")
			}
		case needle:
			if len(items) != 20 || items[0].ID != exact {
				t.Fatalf("HTTP rank: %+v", items)
			}
		case prefix + "only@example.invalid":
			if len(items) != 1 || items[0].ID != emailOnly {
				t.Fatalf("HTTP email: %+v", items)
			}
		default:
			if len(items) != 0 {
				t.Fatal("long valid query unexpectedly matched")
			}
		}
		for _, item := range items {
			if item.Online {
				t.Fatal("hidden online status leaked")
			}
		}
	}
}

// Compare actual PostgreSQL substring positions, not just the top-20 page.
// ASCII and no-target shortcuts and the literal regex must return the same position.
func TestUserSearchFoldPositionParityIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable test database required")
	}
	ctx := context.Background()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	alphabet := []rune(searchx.From + "aAbBdeiouyY 019%_@İıΣ̀̆̃旅行🙂")
	values := []string{"", "ASCII only", "Đà Nẵng", "đà nẵng", "İ I ı Σ", "旅🙂 %_", "AEIOUYD", searchx.From}
	terms := []string{"", "a", "e", "i", "o", "u", "y", "d", "aeiouyd", "đà", "ĐÀ NẴNG", "旅行", "🙂", "%", "_", "@", "İ", "I", "ı", "Σ", "à", "no match"}
	alphabet = append(alphabet, []rune("[](){}.*+?^$|\\-\n\t")...)
	values = append(values, "a.*(x)+[b]{2}^$|\\?", "aXYZxb", "x\ny", "x\ty", strings.Repeat("ă", 254), strings.Repeat("a[", 127), strings.Repeat("ế", 84), strings.Repeat("a", 255))
	terms = append(terms, "[", "]", "^", "$", ".", "*", "+", "?", "(", ")", "{", "}", "|", "\\", "-", "a.*(x)+[b]{2}^$|\\?", "x\ny", "\n", "\t", "(?i)A", "[abc]", strings.Repeat("a", 254), strings.Repeat("a[", 127), strings.Repeat("ế", 84), strings.Repeat("[", 254))

	for _, r := range searchx.From {
		values = append(values, string(r), "z"+string(r)+"a")
		terms = append(terms, string(r))
	}
	random := rand.New(rand.NewSource(61))
	for i := 0; i < 256; i++ {
		buf := make([]rune, 1+random.Intn(30))
		for j := range buf {
			buf[j] = alphabet[random.Intn(len(alphabet))]
		}
		values = append(values, string(buf))
		if i < 32 {
			terms = append(terms, string(buf[:min(3, len(buf))]))
		}
	}
	t.Logf("exact position comparisons: %d", 4*len(values)*len(terms))
	for _, column := range []string{"value", `value COLLATE "C"`} {
		for _, asciiFast := range []bool{true, false} {
			query := userSearchTermSQL + `
 SELECT count(*) FROM unnest($1::text[]) u(value)
 WHERE strpos(` + searchx.FoldSQL(column) + `,(SELECT folded FROM search_term))
 IS DISTINCT FROM ` + userSearchPositionSQL(column, asciiFast)
			// Bound the batch; each needle retains its own query and assertion.
			for chunk := range slices.Chunk(terms, 8) {
				var batch pgx.Batch
				for _, needle := range chunk {
					batch.Queue(query, values, needle)
				}
				results := db.SendBatch(ctx, &batch)
				for _, needle := range chunk {
					var mismatches int
					if err = results.QueryRow().Scan(&mismatches); err != nil {
						_ = results.Close()
						t.Fatalf("%s ASCII=%v needle %q: %v", column, asciiFast, needle, err)
					}
					if mismatches != 0 {
						_ = results.Close()
						t.Fatalf("%s ASCII=%v needle %q: %d position mismatches", column, asciiFast, needle, mismatches)
					}
				}
				if err = results.Close(); err != nil {
					t.Fatal(err)
				}
			}
		}
	}
}
