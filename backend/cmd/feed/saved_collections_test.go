package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSavedCollectionsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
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
	var ids [2]int64
	var names [2]string
	var tokens [3]string
	const secret = "saved-test"
	var keys []string
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if len(keys) > 0 {
			if err := rdb.Del(cleanup, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
	}()
	for i := range ids {
		name := fmt.Sprintf("sc_%d_%d", time.Now().UnixNano(), i)
		names[i] = name
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		device := func(index int) {
			t.Helper()
			sid := uuid.NewString()
			sessionKeys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
			if n, err := rdb.Exists(ctx, sessionKeys...).Result(); err != nil || n != 0 {
				t.Fatalf("fixture session collision %d: %v", n, err)
			}
			keys = append(keys, sessionKeys...)
			if _, err := db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+sid, ids[i], sid); err != nil {
				t.Fatal(err)
			}
			tokens[index], err = authx.Sign(secret, ids[i], name, name, sid)
			if err != nil {
				t.Fatal(err)
			}
		}
		device(i)
		if i == 0 {
			device(2)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	postSnapshots := map[int64]post{}
	newPost := func(owner int, content string) int64 {
		t.Helper()
		p := post{Author: names[owner], AuthorDisplayName: names[owner], Content: content, Visibility: "public"}
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,'public') RETURNING id,created_at,updated_at", ids[owner], content).Scan(&p.ID, &p.CreatedAt, &p.UpdatedAt); err != nil {
			t.Fatal(err)
		}
		postSnapshots[p.ID] = p
		return p.ID
	}
	checkPost := func(p post) {
		t.Helper()
		want, ok := postSnapshots[p.ID]
		if !ok || !p.Saved || p.Content != want.Content || p.Author != want.Author || p.AuthorDisplayName != want.AuthorDisplayName || p.Visibility != want.Visibility || !p.CreatedAt.Equal(want.CreatedAt) || !p.UpdatedAt.Equal(want.UpdatedAt) || len(p.Attachments) != 0 || p.OriginalPost != nil {
			t.Fatal("saved post projection mismatch", p.ID)
		}
	}
	legacy := newPost(0, "legacy")
	shared := newPost(1, "shared")
	own := newPost(0, "own")
	exec("INSERT INTO saved_posts(user_id,post_id) VALUES($1,$2)", ids[0], legacy)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	const base = "/api/feed/saved-collections"
	s.registerSavedCollections(mux)
	mux.Handle("GET /api/posts", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.list)))
	mux.Handle("POST /api/posts/{id}/save", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.toggleSave)))
	request := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	collectionNames := map[int64]string{}
	create := func(name string) int64 {
		t.Helper()
		var c savedCollection
		if err := json.Unmarshal(call(0, "POST", base, fmt.Sprintf(`{"name":%q}`, name), 201), &c); err != nil || c.ID <= 0 || c.PostCount != 0 || c.Name != name {
			t.Fatalf("created %+v %v", c, err)
		}
		collectionNames[c.ID] = name
		return c.ID
	}
	collection := func(id int64) string { return fmt.Sprintf("%s/%d", base, id) }
	item := func(id, post int64) string { return fmt.Sprintf("%s/posts/%d", collection(id), post) }
	saved := func(actor int, id int64) map[int64]bool {
		t.Helper()
		path := "/api/posts?scope=saved&limit=100"
		if id != 0 {
			path += fmt.Sprintf("&collection=%d", id)
		}
		var items []post
		if err := json.Unmarshal(call(actor, "GET", path, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		result := map[int64]bool{}
		for _, p := range items {
			checkPost(p)
			if result[p.ID] {
				t.Fatal("duplicate saved post", p.ID)
			}
			result[p.ID] = true
		}
		return result
	}
	counts := func() map[int64]int64 {
		t.Helper()
		var items []savedCollection
		if err := json.Unmarshal(call(0, "GET", base, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		out := map[int64]int64{}
		for _, c := range items {
			if name, ok := collectionNames[c.ID]; !ok || c.Name != name {
				t.Fatal("collection name or identity changed")
			}
			if _, exists := out[c.ID]; exists {
				t.Fatal("duplicate collection")
			}
			out[c.ID] = c.PostCount
		}
		if len(out) != len(collectionNames) {
			t.Fatal("collection list lost records")
		}
		return out
	}
	check := func(got map[int64]bool, want ...int64) {
		t.Helper()
		if len(got) != len(want) {
			t.Fatalf("items %v want %v", got, want)
		}
		for _, id := range want {
			if !got[id] {
				t.Fatalf("missing %d: %v", id, got)
			}
		}
	}
	snapshot := func(user int64) string {
		t.Helper()
		var rows string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'collections',(SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM saved_collections c WHERE c.user_id=$1),
 'saved',(SELECT jsonb_agg(to_jsonb(p) ORDER BY p.post_id) FROM saved_posts p WHERE p.user_id=$1),
 'items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY i.collection_id,i.post_id) FROM saved_collection_items i WHERE i.user_id=$1))::text`, user).Scan(&rows); err != nil {
			t.Fatal(err)
		}
		return rows
	}
	var peer savedCollection
	if err := json.Unmarshal(call(1, "POST", base, `{"name":"Trips"}`, 201), &peer); err != nil || peer.ID <= 0 {
		t.Fatalf("peer collection: %+v %v", peer, err)
	}
	call(1, "PUT", item(peer.ID, shared), "", 204)
	peerBefore := snapshot(ids[1])
	checkPeer := func() {
		t.Helper()
		if snapshot(ids[1]) != peerBefore {
			t.Fatal("peer collection or saved post changed")
		}
		check(saved(1, 0), shared)
		check(saved(1, peer.ID), shared)
	}
	var watched []int64
	views := func() []string {
		t.Helper()
		var result []string
		for _, actor := range []int{0, 2, 1} {
			result = append(result, string(call(actor, "GET", base, "", 200)), string(call(actor, "GET", "/api/posts?scope=saved&limit=100", "", 200)))
			collections := watched
			if actor == 1 {
				collections = []int64{peer.ID}
			}
			for _, id := range collections {
				result = append(result, string(call(actor, "GET", fmt.Sprintf("/api/posts?scope=saved&collection=%d", id), "", 200)))
			}
		}
		return result
	}
	fault := func(table, event, predicate string, attempt func()) {
		t.Helper()
		before, foreign, beforeViews := snapshot(ids[0]), snapshot(ids[1]), views()
		ident := fmt.Sprintf("saved_collection_commit_fixture_%d", ids[0])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture saved collection commit fault'; END $$")
		defer func() {
			if _, err := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); err != nil {
				t.Error(err)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
		defer func() {
			if _, err := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON "+table); err != nil {
				t.Error(err)
			}
		}()
		attempt()
		if snapshot(ids[0]) != before || snapshot(ids[1]) != foreign || !slices.Equal(views(), beforeViews) {
			t.Fatal("failed commit altered saved rows or device views")
		}
	}
	check(saved(0, 0), legacy)
	fault("saved_collections", "INSERT", fmt.Sprintf("NEW.user_id=%d", ids[0]), func() {
		call(0, "POST", base, `{"name":"  Trips  "}`, 503)
	})
	var first savedCollection
	if err := json.Unmarshal(call(2, "POST", base, `{"name":"  Trips  "}`, 201), &first); err != nil || first.ID <= 0 || first.PostCount != 0 || first.Name != "Trips" {
		t.Fatalf("retry create: %+v %v", first, err)
	}
	collectionNames[first.ID] = first.Name
	a, b := first.ID, create("Work")
	watched = []int64{a, b}
	checkPeer()
	call(0, "POST", base, `{"name":"trips"}`, 409)
	call(0, "POST", base, `{"name":""}`, 400)
	call(0, "POST", base, fmt.Sprintf(`{"name":%q}`, strings.Repeat("x", 61)), 400)
	call(0, "PATCH", collection(a), `{"name":"WORK"}`, 409)
	fault("saved_collections", "UPDATE", fmt.Sprintf("NEW.user_id=%d AND NEW.id=%d", ids[0], a), func() {
		call(0, "PATCH", collection(a), `{"name":"Travel"}`, 503)
	})
	var renamed savedCollection
	if err := json.Unmarshal(call(2, "PATCH", collection(a), `{"name":"Travel"}`, 200), &renamed); err != nil || renamed != (savedCollection{ID: a, Name: "Travel", PostCount: 0}) {
		t.Fatal("rename changed collection projection", err)
	}
	collectionNames[a] = renamed.Name
	call(1, "PATCH", collection(a), `{"name":"stolen"}`, 404)
	call(1, "DELETE", collection(a), "", 404)
	call(1, "PUT", item(a, shared), "", 404)
	call(1, "DELETE", item(a, shared), "", 404)
	call(1, "GET", fmt.Sprintf("/api/posts?scope=saved&collection=%d", a), "", 404)
	call(0, "GET", fmt.Sprintf("/api/posts?scope=public&collection=%d", a), "", 400)
	fault("saved_collection_items", "INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.collection_id=%d AND NEW.post_id=%d", ids[0], a, shared), func() {
		call(0, "PUT", item(a, shared), "", 503)
	})
	check(saved(2, 0), legacy)
	call(2, "PUT", item(a, shared), "", 204)
	check(saved(2, a), shared)
	check(saved(2, 0), legacy, shared)
	retried := snapshot(ids[0])
	call(0, "PUT", item(a, shared), "", 204)
	if snapshot(ids[0]) != retried {
		t.Fatal("duplicate put changed saved rows")
	}
	checkPeer()
	call(0, "PUT", item(b, shared), "", 204)
	call(0, "PUT", item(a, own), "", 204)
	check(saved(0, a), shared, own)
	check(saved(0, b), shared)
	check(saved(0, 0), legacy, shared, own)
	if c := counts(); c[a] != 2 || c[b] != 1 {
		t.Fatalf("counts %v", c)
	}
	exec("UPDATE posts SET visibility='private' WHERE id=$1", shared)
	call(0, "PUT", item(a, shared), "", 404)
	check(saved(0, a), own)
	check(saved(0, b))
	if c := counts(); c[a] != 1 || c[b] != 0 {
		t.Fatalf("hidden counts %v", c)
	}
	exec("UPDATE posts SET visibility='public' WHERE id=$1", shared)
	check(saved(0, b), shared)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	check(saved(0, a), own)
	if c := counts(); c[a] != 1 || c[b] != 0 {
		t.Fatalf("blocked counts %v", c)
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	fault("saved_collection_items", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.collection_id=%d AND OLD.post_id=%d", ids[0], a, shared), func() {
		call(0, "DELETE", item(a, shared), "", 503)
	})
	call(2, "DELETE", item(a, shared), "", 204)
	check(saved(2, a), own)
	check(saved(2, 0), legacy, shared, own)
	removed := snapshot(ids[0])
	call(0, "DELETE", item(a, shared), "", 204)
	if snapshot(ids[0]) != removed {
		t.Fatal("duplicate delete changed saved rows")
	}
	checkPeer()
	check(saved(0, a), own)
	check(saved(0, b), shared)
	call(0, "PUT", item(a, shared), "", 204)
	fault("saved_posts", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.post_id=%d", ids[0], shared), func() {
		call(0, "POST", fmt.Sprintf("/api/posts/%d/save", shared), "", 500)
	})
	call(2, "POST", fmt.Sprintf("/api/posts/%d/save", shared), "", 200)
	check(saved(2, a), own)
	check(saved(2, b))
	check(saved(2, 0), legacy, own)
	checkPeer()
	check(saved(0, a), own)
	check(saved(0, b))
	check(saved(0, 0), legacy, own)
	fault("saved_collections", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.id=%d", ids[0], a), func() {
		call(0, "DELETE", collection(a), "", 503)
	})
	call(2, "DELETE", collection(a), "", 204)
	delete(collectionNames, a)
	watched = []int64{b}
	check(saved(2, 0), legacy, own)
	check(saved(2, b))
	deleted := snapshot(ids[0])
	call(0, "DELETE", collection(a), "", 404)
	if snapshot(ids[0]) != deleted {
		t.Fatal("repeated collection delete changed saved rows")
	}
	checkPeer()
	check(saved(0, 0), legacy, own)
	call(0, "GET", fmt.Sprintf("/api/posts?scope=saved&collection=%d", a), "", 404)
	for i := 1; i < 49; i++ {
		create(fmt.Sprintf("Other %d", i))
	}
	start := make(chan struct{})
	results := make(chan *httptest.ResponseRecorder, 2)
	for i := range 2 {
		go func(i int) { <-start; results <- request(0, "POST", base, fmt.Sprintf(`{"name":"Race %d"}`, i)) }(i)
	}
	close(start)
	success, conflicts := 0, 0
	for range 2 {
		result := <-results
		switch result.Code {
		case 201:
			success++
			var winner savedCollection
			if err := json.Unmarshal(result.Body.Bytes(), &winner); err != nil || winner.ID <= 0 || winner.PostCount != 0 || (winner.Name != "Race 0" && winner.Name != "Race 1") {
				t.Fatal("race winner metadata mismatch", err)
			}
			collectionNames[winner.ID] = winner.Name
		case 409:
			conflicts++
		default:
			t.Fatalf("limit race %d", result.Code)
		}
	}
	if success != 1 || conflicts != 1 || len(counts()) != 50 {
		t.Fatalf("limit success=%d conflicts=%d", success, conflicts)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	check(saved(0, 0), legacy, own)
	t.Run("large_overlapping_collections_across_devices", func(t *testing.T) {
		var second int64
		if err := db.QueryRow(ctx, "SELECT id FROM saved_collections WHERE user_id=$1 AND name='Other 1'", ids[0]).Scan(&second); err != nil {
			t.Fatal(err)
		}
		rows, err := db.Query(ctx, `INSERT INTO posts(user_id,content,visibility)
 SELECT $1,'Saved journey '||i,'public' FROM generate_series(1,205) i RETURNING id,content,created_at,updated_at`, ids[0])
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		var large []int64
		expectedContent := map[string]bool{}
		for i := 1; i <= 205; i++ {
			expectedContent[fmt.Sprintf("Saved journey %d", i)] = true
		}
		for rows.Next() {
			p := post{Author: names[0], AuthorDisplayName: names[0], Visibility: "public"}
			if err := rows.Scan(&p.ID, &p.Content, &p.CreatedAt, &p.UpdatedAt); err != nil {
				t.Fatal(err)
			}
			if !expectedContent[p.Content] {
				t.Fatal("unexpected or duplicate saved journey")
			}
			delete(expectedContent, p.Content)
			postSnapshots[p.ID] = p
			large = append(large, p.ID)
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
		rows.Close()
		if len(large) != 205 || len(expectedContent) != 0 {
			t.Fatal("invalid large collection fixture")
		}
		slices.Sort(large)
		slices.Reverse(large)
		var subset []int64
		for i, id := range large {
			if i%2 == 0 {
				subset = append(subset, id)
			}
		}
		exec("INSERT INTO saved_posts(user_id,post_id) SELECT $1,unnest($2::bigint[])", ids[0], large)
		exec("INSERT INTO saved_collection_items(collection_id,user_id,post_id) SELECT $1,$2,unnest($3::bigint[])", b, ids[0], large)
		exec("INSERT INTO saved_collection_items(collection_id,user_id,post_id) SELECT $1,$2,unnest($3::bigint[])", second, ids[0], subset)
		before := snapshot(ids[0])
		for _, actor := range []int{0, 2} {
			var collections []savedCollection
			if err := json.Unmarshal(call(actor, "GET", base, "", 200), &collections); err != nil || len(collections) != 50 {
				t.Fatalf("device %d collections: %d %v", actor, len(collections), err)
			}
			var last int64
			for _, c := range collections {
				if name, ok := collectionNames[c.ID]; c.ID <= last || !ok || c.Name != name {
					t.Fatal("collection identity, order or name changed")
				}
				last = c.ID
				expected := int64(0)
				switch c.ID {
				case b:
					expected = 205
				case second:
					expected = 103
				}
				if c.PostCount != expected {
					t.Fatalf("collection %d count %d want %d", c.ID, c.PostCount, expected)
				}
			}
		}
		for _, c := range []struct {
			id   int64
			want []int64
		}{
			{b, large}, {second, subset}, {0, append(slices.Clone(large), own, legacy)},
		} {
			const limit = 37
			path := fmt.Sprintf("/api/posts?scope=saved&limit=%d", limit)
			if c.id != 0 {
				path += fmt.Sprintf("&collection=%d", c.id)
			}
			var cursor int64
			for offset := 0; offset < len(c.want); offset += limit {
				end := min(offset+limit, len(c.want))
				requestPath := path
				if cursor > 0 {
					requestPath += fmt.Sprintf("&before=%d", cursor)
				}
				actor := 2 * ((offset / limit) % 2)
				var page []post
				if err := json.Unmarshal(call(actor, "GET", requestPath, "", 200), &page); err != nil || len(page) != end-offset {
					t.Fatalf("collection %d page %d: %d %v", c.id, offset, len(page), err)
				}
				for i, p := range page {
					checkPost(p)
					if p.ID != c.want[offset+i] || !p.Saved {
						t.Fatalf("collection %d page %d item %d: %d/%d", c.id, offset, i, p.ID, c.want[offset+i])
					}
				}
				cursor = page[len(page)-1].ID
			}
			var terminal []post
			if err := json.Unmarshal(call(2, "GET", path+fmt.Sprintf("&before=%d", cursor), "", 200), &terminal); err != nil || len(terminal) != 0 {
				t.Fatalf("collection %d terminal: %d %v", c.id, len(terminal), err)
			}
		}
		if snapshot(ids[0]) != before {
			t.Fatal("reading paginated collections changed persisted data")
		}
		checkPeer()
	})
}
