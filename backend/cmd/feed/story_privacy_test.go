package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync"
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

func TestStoryPrivacyIntegration(t *testing.T) {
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
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "story-privacy-fixture"
	var ids [4]int64
	var names, tokens, sessions [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("hidden_story_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	firstTime := time.Now().Unix()
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for scope, window := range map[string]int64{"story-view": 60, "story-like": 60, "report": 3600} {
				for bucket := firstTime / window; bucket <= end/window; bucket++ {
					owned = append(owned, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstTime)...).Result(); err != nil || n != 0 {
		t.Fatal("story privacy fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix())
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("story privacy fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("story privacy fixture keys remain", err)
		}
	}()
	var fetches atomic.Int64
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" || !strings.Contains(r.URL.Path, fmt.Sprintf("/story/%d/", ids[0])) {
			t.Error("unexpected fake provider call")
			w.WriteHeader(400)
			return
		}
		fetches.Add(1)
		w.Header().Set("Content-Type", "image/png")
		if r.Header.Get("Range") == "bytes=0-2" {
			w.Header().Set("Content-Range", "bytes 0-2/7")
			w.WriteHeader(206)
			w.Write([]byte("fix"))
			return
		}
		w.Write([]byte("fixture"))
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "MEDIA_PUBLIC_ORIGIN": "https://media.example.invalid"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	var active, highlight int64
	for i, ptr := range []*int64{&active, &highlight} {
		ref := fmt.Sprintf("s3://fixture/chatnet/story/%d/%s.png", ids[0], uuid.NewString())
		if e = db.QueryRow(ctx, "INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'fixture.png','image/png',7,'image') RETURNING id", ids[0], ref).Scan(ptr); e != nil {
			t.Fatal(e)
		}
		if i == 1 {
			exec("UPDATE stories SET expires_at=NOW()-interval '1 hour',highlight_title='fixture' WHERE id=$1", *ptr)
		}
		defer db.Exec(context.Background(), "DELETE FROM stories WHERE id=$1", *ptr)
	}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{"GET /api/stories": s.listStories, "GET /api/stories/references": s.listStoryReferences, "GET /api/stories/highlights": s.listStoryHighlights,
		"GET /api/stories/privacy/hidden-viewers": s.storyHiddenViewers, "PUT /api/stories/privacy/hidden-viewers": s.storyHiddenViewers,
		"GET /api/stories/{id}/like": s.getStoryLikes, "PUT /api/stories/{id}/like": s.changeStoryLike, "DELETE /api/stories/{id}/like": s.changeStoryLike,
		"PUT /api/stories/{id}/view": s.recordStoryView, "GET /api/stories/{id}/views": s.listStoryViews, "POST /api/feed/reports": s.reportFeed} {
		mux.Handle(path, authx.CachedSessionMiddleware(secret, db, rdb, h))
	}
	mux.HandleFunc("GET /api/stories/{id}/media", s.serveStoryMedia)
	req := func(actor int, method, path, body, rangeHeader string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		if rangeHeader != "" {
			r.Header.Set("Range", rangeHeader)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body, "")
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	privacy := "/api/stories/privacy/hidden-viewers"
	base := fmt.Sprintf("/api/stories/%d", active)
	refs := fmt.Sprintf("/api/stories/references?ids=%d,%d", active, highlight)
	high := "/api/stories/highlights?username=" + names[0]
	storyURL := func(actor int, path string, id int64, want bool) string {
		t.Helper()
		var items []story
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &items); e != nil {
			t.Fatal(e)
		}
		for _, item := range items {
			if item.ID == id {
				if !want || item.Attachment == nil || item.Attachment.URL == "" {
					t.Fatal("unexpected story or missing media", item)
				}
				u, e := url.Parse(item.Attachment.URL)
				if e != nil || u.Host != "media.example.invalid" || !strings.HasSuffix(u.Path, "/media") {
					t.Fatal("raw media URL", item.Attachment.URL)
				}
				return u.RequestURI()
			}
		}
		if want {
			t.Fatalf("story missing %d", id)
		}
		return ""
	}
	old := storyURL(1, refs, active, true)
	oldHighlight := storyURL(1, high, highlight, true)
	storyURL(1, "/api/stories", active, true)
	if string(call(-1, "GET", old, "", 200)) != "fixture" {
		t.Fatal("bad media bytes")
	}
	if w := req(-1, "GET", old, "", "bytes=0-2"); w.Code != 206 || w.Body.String() != "fix" {
		t.Fatal("range failed", w.Code, w.Body.String())
	}
	call(2, "GET", old, "", 404) // mismatched authenticated viewer
	call(-1, "GET", base+"/media", "", 404)
	u, err := url.Parse(old)
	if err != nil {
		t.Fatal(err)
	}
	q := u.Query()
	q.Set("viewer", fmt.Sprint(ids[2]))
	u.RawQuery = q.Encode()
	call(-1, "GET", u.RequestURI(), "", 404)
	q = u.Query()
	q.Set("sig", strings.Repeat("0", 64))
	u.RawQuery = q.Encode()
	call(-1, "GET", u.RequestURI(), "", 404)
	call(1, "PUT", base+"/like", `{"emoji":"👍"}`, 204)
	call(1, "PUT", base+"/view", "", 204)
	call(1, "GET", base+"/like", "", 200)
	report := fmt.Sprintf(`{"targetType":"story","targetId":%d,"reason":"test fixture report"}`, active)
	call(1, "POST", "/api/feed/reports", report, 201)
	call(0, "PUT", privacy, fmt.Sprintf(`{"userIds":[%d,%d]}`, ids[0], ids[1]), 400)
	call(0, "PUT", privacy, fmt.Sprintf(`{"userIds":[%d,%d]}`, ids[1], ids[1]), 400)
	var over []int64
	for i := int64(1); i <= 501; i++ {
		over = append(over, i)
	}
	b, _ := json.Marshal(map[string]any{"userIds": over})
	call(0, "PUT", privacy, string(b), 400)
	call(0, "PUT", privacy, fmt.Sprintf(`{"userIds":[%d]}`, ids[1]), 200)
	storyURL(1, "/api/stories", active, false)
	storyURL(1, refs, active, false)
	storyURL(1, high, highlight, false)
	storyURL(0, refs, active, true)
	storyURL(2, refs, active, true)
	storyURL(2, high, highlight, true)
	before := fetches.Load()
	call(-1, "GET", old, "", 404)
	call(-1, "GET", oldHighlight, "", 404)
	if fetches.Load() != before {
		t.Fatal("denied media called provider")
	}
	call(1, "GET", base+"/like", "", 404)
	call(1, "PUT", base+"/like", `{"emoji":"👍"}`, 404)
	call(1, "DELETE", base+"/like", "", 404)
	call(1, "PUT", base+"/view", "", 404)
	call(1, "GET", base+"/views", "", 404)
	call(1, "POST", "/api/feed/reports", report, 404)
	call(0, "GET", base+"/views", "", 200)
	// Concurrent replace is atomic: the final list is exactly one request.
	var wg sync.WaitGroup
	result := make(chan int, 2)
	for _, body := range []string{fmt.Sprintf(`{"userIds":[%d,%d]}`, ids[1], ids[2]), fmt.Sprintf(`{"userIds":[%d]}`, ids[3])} {
		wg.Add(1)
		go func(b string) { defer wg.Done(); result <- req(0, "PUT", privacy, b, "").Code }(body)
	}
	wg.Wait()
	close(result)
	for status := range result {
		if status != 200 {
			t.Fatal("concurrent privacy", status)
		}
	}
	var list struct{ UserIDs []int64 }
	if e = json.Unmarshal(call(0, "GET", privacy, "", 200), &list); e != nil {
		t.Fatal(e)
	}
	if !(len(list.UserIDs) == 2 && list.UserIDs[0] == ids[1] && list.UserIDs[1] == ids[2]) && !(len(list.UserIDs) == 1 && list.UserIDs[0] == ids[3]) {
		t.Fatal("partial list", list)
	}
	if e = json.Unmarshal(call(1, "GET", privacy, "", 200), &list); e != nil || len(list.UserIDs) != 0 {
		t.Fatal("privacy list leaked")
	}
	call(0, "PUT", privacy, `{"userIds":[]}`, 200)
	storyURL(1, refs, active, true)
	call(-1, "GET", old, "", 200)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1])
	storyURL(1, refs, active, false)
	call(-1, "GET", old, "", 404)
}
