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
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Original independently folded query for compatibility assertions.
var discoverPostsBaselineSQL62 = `
 WITH page AS MATERIALIZED (
 SELECT p.id,p.user_id,u.username,COALESCE(u.display_name,'') AS display,p.content,p.topic_names,p.created_at,` + postPlaceSQL + ` AS place
 FROM posts p JOIN users u ON p.user_id=u.id LEFT JOIN places l ON l.id=p.place_id
 WHERE p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND ($1::bigint=0 OR p.id<$1) AND ` + feedAccessSQL + ` AND ` + placeAllowedSQL + `
 AND ($3='' OR strpos(` + searchx.FoldSQL("concat_ws(' ',u.username,u.display_name,p.content,l.name,array_to_string(p.topic_names,' '))") + `,` + searchx.FoldSQL("$3") + `)>0)
 ORDER BY p.id DESC LIMIT $4)
 SELECT page.*,COALESCE((SELECT jsonb_agg(jsonb_build_object('id',a.id,'storageRef',a.storage_ref,'kind',a.kind,
 'contentType',a.content_type,'sizeBytes',a.size_bytes,'name',a.original_name) ORDER BY a.position,a.id)
 FROM post_attachments a WHERE a.post_id=page.id AND a.kind IN ('image','video','audio')), '[]'::jsonb)
 FROM page ORDER BY page.id DESC`

func TestDiscoverPostsFoldMatchParityIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable DB required")
	}
	ctx := context.Background()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	alphabet := []rune(searchx.From + "aAbBdeiouyY 019%_@İıΣ\u0300\u0306\u0303旅行🙂[](){}.*+?^$|\\-\n\t")
	values := []string{"", "ASCII only", "Đà Nẵng", "đa\u0300 na\u0306\u0303ng", "İ I ı Σ", "旅🙂 %_", "AEIOUYD", searchx.From, "a.*(x)+[b]{2}^$|\\?", "aXYZxb", "x\ny", "x\ty", strings.Repeat("ă", 100), strings.Repeat("a", 101)}
	terms := []string{"", "a", "e", "i", "o", "u", "y", "d", "aeiouyd", "đà", "ĐÀ NẴNG", "旅行", "🙂", "%", "_", "@", "İ", "I", "ı", "Σ", "a\u0300", "no match", "[", "]", "^", "$", ".", "*", "+", "?", "(", ")", "{", "}", "|", "\\", "-", "a.*(x)+[b]{2}^$|\\?", "x\ny", "\n", "\t", "x\ty", "(?i)A", "[abc]", strings.Repeat("a", 100), strings.Repeat("ă", 100), strings.Repeat("[", 100)}
	for _, r := range searchx.From {
		values = append(values, string(r), "z"+string(r)+"a")
		terms = append(terms, string(r))
	}
	random := rand.New(rand.NewSource(62))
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
	t.Logf("exact match comparisons: %d", 2*len(values)*len(terms))
	for _, column := range []string{"value", `value COLLATE "C"`} {
		query := "WITH " + discoverPostsSearchCTEs + `
 SELECT count(*) FROM unnest($1::text[]) u(value) WHERE $2::bigint=0 AND
 (strpos(` + searchx.FoldSQL(column) + `,` + searchx.FoldSQL("$3") + `)>0)
 IS DISTINCT FROM (` + discoverPostsSearchMatchSQL(column) + `)`
		for _, needle := range terms {
			var mismatches int
			if err = db.QueryRow(ctx, query, values, int64(0), needle).Scan(&mismatches); err != nil {
				t.Fatalf("needle %q: %v", needle, err)
			}
			if mismatches != 0 {
				t.Fatalf("%s needle %q: %d mismatches", column, needle, mismatches)
			}
		}
	}
}

func TestDiscoverPostsSearchVisibilityParityIntegration(t *testing.T) {
	f := newCommentVolumeFixture(t, 1)
	ctx := context.Background()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	prefix := fmt.Sprintf("dp62_%d_", time.Now().UnixNano())
	var users []int64
	t.Cleanup(func() {
		for _, id := range users {
			if _, err := f.db.Exec(ctx, "DELETE FROM users WHERE id=$1", id); err != nil {
				t.Error(err)
			}
		}
	})
	addUser := func(label string) int64 {
		t.Helper()
		var id int64
		if err := f.db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", prefix+label+"@example.invalid", prefix+label, "Nguyễn 旅行").Scan(&id); err != nil {
			t.Fatal(err)
		}
		users = append(users, id)
		return id
	}
	blockedA, blockedB := addUser("blocked_a"), addUser("blocked_b")
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", f.viewer, blockedA, blockedB)
	// Match across username/display/content as well as per-field substrings.
	author := addUser("author")
	query := prefix + "literal.*[x]\\?"
	content := query + " Đà Nẵng 旅🙂"
	var good []int64
	post := func(uid int64, visibility, text string) int64 {
		t.Helper()
		var id int64
		if err := f.db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,publish_location,topic_names,topic_keys,place_id)
 VALUES($1,$2,$3,'{"latitude":21.01,"longitude":105.8}'::jsonb,ARRAY['Ẩm thực'],ARRAY['ẩm thực'],'wd-Q25281') RETURNING id`, uid, text, visibility).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	for i := 0; i < 8; i++ {
		good = append(good, post(author, "public", content+fmt.Sprint(i)))
	}
	// A newer similar string must not match the literal regex punctuation.
	post(author, "public", prefix+"literalAxx? Đà Nẵng")
	post(blockedA, "public", content)
	post(blockedB, "public", content)
	post(author, "friends", content)
	post(author, "private", content)
	muted := post(author, "public", content)
	exec("UPDATE posts SET topic_names=ARRAY['Homestay'],topic_keys=ARRAY['homestay'] WHERE id=$1", muted)
	exec("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'homestay','mute')", f.viewer)
	reported := post(author, "public", content)
	exec("INSERT INTO feed_reports(reporter_id,target_type,target_id,reason,status) VALUES($1,'post',$2,'fixture','pending')", f.viewer, reported)
	archived := post(author, "public", content)
	exec("UPDATE posts SET archived_at=now() WHERE id=$1", archived)
	removed := post(author, "public", content)
	exec("UPDATE posts SET moderation_removed_at=now() WHERE id=$1", removed)
	repost := post(author, "public", content)
	exec("UPDATE posts SET repost_of=$2,repost_kind='quote' WHERE id=$1", repost, good[0])
	var group int64
	if err := f.db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group',$1,$2) RETURNING id", prefix, f.viewer).Scan(&group); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err := f.db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", group); err != nil {
			t.Error(err)
		}
	})
	community := post(author, "public", content)
	exec("UPDATE posts SET community_id=$2 WHERE id=$1", community, group)
	exec(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,'s3://test/private-fixture','hidden.jpg','image/jpeg',32,'image',0)`, good[7])
	tx, err := f.db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	// Check independently against original SQL under both planner modes.
	read := func(sql string, before int64, q string) string {
		t.Helper()
		r, e := tx.Query(ctx, sql, before, f.viewer, q, 4)
		if e != nil {
			t.Fatal(e)
		}
		rows, e := pgx.CollectRows(r, func(row pgx.CollectableRow) ([]any, error) { return row.Values() })
		if e != nil {
			t.Fatal(e)
		}
		b, e := json.Marshal(rows)
		if e != nil {
			t.Fatal(e)
		}
		return string(b)
	}
	for _, mode := range []string{"force_custom_plan", "force_generic_plan"} {
		if _, err = tx.Exec(ctx, "SET LOCAL plan_cache_mode="+mode); err != nil {
			t.Fatal(err)
		}
		for _, q := range []string{query, prefix + "literal", prefix + "author nguyen", "da nang", "旅行", "🙂", "Ẩm thực", "%", "[x]", "\\?", "no such " + prefix} {
			for _, before := range []int64{0, good[5]} {
				want, got := read(discoverPostsBaselineSQL62, before, q), read(discoverPostsSearchSQL, before, q)
				if want != got {
					t.Fatalf("%s query %q cursor %d: projection differs", mode, q, before)
				}
			}
		}
	}
	if err = tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	h := authx.Middleware("comment-volume", http.HandlerFunc((&server{db: f.db}).discoverPosts))
	type page struct {
		Items      []discoverPost
		NextCursor *int64
	}
	request := func(q string, before int64, limit int) page {
		t.Helper()
		path := "/api/feed/discover/posts?q=" + url.QueryEscape(q) + fmt.Sprintf("&limit=%d", limit)
		if before != 0 {
			path += fmt.Sprintf("&before=%d", before)
		}
		r := httptest.NewRequest("GET", path, nil)
		r.Header.Set("Authorization", "Bearer "+f.token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var p page
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &p) != nil {
			t.Fatalf("HTTP %d: %s", w.Code, w.Body.String())
		}
		if strings.Contains(w.Body.String(), "publishLocation") || strings.Contains(w.Body.String(), "latitude") || strings.Contains(w.Body.String(), "s3://") {
			t.Fatal("private media/location exposed")
		}
		return p
	}
	var got []int64
	var cursor int64
	for {
		p := request(query, cursor, 3)
		for _, post := range p.Items {
			got = append(got, post.ID)
		}
		if p.NextCursor == nil {
			break
		}
		if *p.NextCursor >= cursor && cursor != 0 {
			t.Fatal("cursor did not decrease")
		}
		cursor = *p.NextCursor
		if len(got) > len(good) {
			t.Fatal("pagination repeated or leaked hidden posts")
		}
	}
	slices.Reverse(good)
	if !slices.Equal(got, good) {
		t.Fatalf("literal/visibility/page got %v want %v", got, good)
	}
	for _, path := range []string{
		"/api/feed/discover/posts?q=" + url.QueryEscape(strings.Repeat("ế", 101)),
		"/api/feed/discover/posts?before=0",
		"/api/feed/discover/posts?limit=31",
	} {
		r := httptest.NewRequest("GET", path, nil)
		r.Header.Set("Authorization", "Bearer "+f.token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != 400 {
			t.Fatalf("invalid discovery filter status %d: %s", w.Code, w.Body.String())
		}
	}

}
