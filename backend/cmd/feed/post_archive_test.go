package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPostArchiveIntegration(t *testing.T) {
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
	const secret = "archive-fixture"
	var ids [3]int64
	var names, tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	cleanSession := func(userID int64, sid string) {
		t.Helper()
		if err := rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", userID, sid)).Err(); err != nil {
			t.Error("fixture session cache cleanup", err)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("pa_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		defer cleanSession(ids[i], sid)
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	otherSession := uuid.NewString()
	defer cleanSession(ids[0], otherSession)
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[0]+"-fixture-second", ids[0], otherSession)
	otherToken, e := authx.Sign(secret, ids[0], names[0], names[0], otherSession)
	if e != nil {
		t.Fatal(e)
	}
	var id int64
	const text = "unique archive fixture"
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,place_id,publish_location) VALUES($1,$2,'public','vn-01',$3::jsonb) RETURNING id", ids[0], text, `{"latitude":12.3,"longitude":45.6}`).Scan(&id); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM posts WHERE id=$1", id)
	// Clean only this fixture's minute-scoped write limits.
	firstBucket := time.Now().Unix() / 60
	defer func() {
		lastBucket := time.Now().Unix() / 60
		for bucket := firstBucket; bucket <= lastBucket; bucket++ {
			for _, userID := range ids {
				for _, scope := range []string{"comment", "repost", "post-view"} {
					key := fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, userID)
					if err := rdb.Del(context.Background(), key).Err(); err != nil {
						t.Error("fixture feed rate key cleanup", err)
					}
				}
			}
		}
	}()
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/posts": s.list, "GET /api/posts/{id}": s.detailPost, "PUT /api/posts/{id}/archive": s.setPostArchive,
		"PUT /api/posts/{id}/view": s.recordPostView, "GET /api/posts/{id}/insights": s.postInsights,
		"POST /api/posts/{id}/comments": s.addComment, "GET /api/posts/{id}/comments": s.listCommentPage,
		"POST /api/posts/{id}/repost": s.createRepost, "POST /api/posts/{id}/save": s.toggleSave,
		"POST /api/posts/{id}/reactions": s.react, "GET /api/feed/discover/posts": s.discoverPosts, "POST /api/posts/nearby": s.nearbyPosts,
		"GET /api/feed/places/{place}/posts": s.placePosts,
	} {
		mux.Handle(path, authx.CachedSessionMiddleware(secret, db, rdb, h))
	}
	s.registerSavedCollections(mux)
	base := fmt.Sprintf("/api/posts/%d", id)
	req := func(actor int, method, path, body string, key ...string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if len(key) > 0 {
			r.Header.Set("Idempotency-Key", key[0])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int, key ...string) []byte {
		t.Helper()
		w := req(actor, method, path, body, key...)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	call(1, "PUT", base+"/view", `{"source":"search_share"}`, 204)
	call(1, "POST", base+"/comments", `{"content":"keep comment"}`, 201)
	call(1, "POST", base+"/reactions", `{"emoji":"👍"}`, 200)
	call(1, "POST", base+"/save", "", 200)
	var collection savedCollection
	if e = json.Unmarshal(call(1, "POST", "/api/feed/saved-collections", `{"name":"Saved fixture"}`, 201), &collection); e != nil {
		t.Fatal(e)
	}
	collPath := fmt.Sprintf("/api/feed/saved-collections/%d/posts/%d", collection.ID, id)
	call(1, "PUT", collPath, "", 204)
	var repost post
	if e = json.Unmarshal(call(1, "POST", base+"/repost", `{"kind":"quick","content":""}`, 201), &repost); e != nil {
		t.Fatal(e)
	}
	// Quick repost returns the source representation and MyRepostID of the
	// new row. Checking repost.ID would only retest the source.
	repostID := repost.MyRepostID
	if repost.ID != id || repostID <= 0 || repostID == id {
		t.Fatal("quick repost response missing distinct repost ID")
	}
	var linked bool
	if err := db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM posts WHERE id=$1 AND repost_of=$2 AND user_id=$3 AND repost_kind='quick')", repostID, id, ids[1]).Scan(&linked); err != nil || !linked {
		t.Fatal("repost fixture not persisted", err)
	}
	repostPath := fmt.Sprintf("/api/posts/%d", repostID)
	savedPath := fmt.Sprintf("/api/posts?scope=saved&collection=%d", collection.ID)
	has := func(raw []byte, ids ...int64) bool {
		t.Helper()
		var list []post
		if e := json.Unmarshal(raw, &list); e != nil {
			t.Fatal(e)
		}
		for _, p := range list {
			for _, id := range ids {
				if p.ID == id {
					return true
				}
			}
		}
		return false
	}
	checkCount := func(want int64) {
		t.Helper()
		var list []savedCollection
		if e := json.Unmarshal(call(1, "GET", "/api/feed/saved-collections", "", 200), &list); e != nil {
			t.Fatal(e)
		}
		for _, c := range list {
			if c.ID == collection.ID {
				if c.PostCount != want {
					t.Fatal("collection count", c.PostCount, want)
				}
				return
			}
		}
		t.Fatal("collection missing")
	}
	checkDiscovery := func(actor int, want bool) {
		t.Helper()
		for _, tc := range []struct{ m, p, b string }{{"GET", "/api/feed/discover/posts?q=unique%20archive%20fixture", ""}, {"GET", "/api/feed/places/vn-01/posts", ""}, {"POST", "/api/posts/nearby", `{"latitude":12.3,"longitude":45.6}`}} {
			var page struct {
				Items []struct{ ID int64 }
				Posts []struct{ ID int64 }
			}
			if e := json.Unmarshal(call(actor, tc.m, tc.p, tc.b, 200), &page); e != nil {
				t.Fatal(e)
			}
			found := false
			for _, p := range append(page.Items, page.Posts...) {
				if p.ID == id {
					found = true
				}
			}
			if found != want {
				t.Fatalf("%s actor%d found=%v want=%v", tc.p, actor, found, want)
			}
		}
	}
	if !has(call(1, "GET", savedPath, "", 200), id) {
		t.Fatal("saved before archive")
	}
	checkCount(1)
	checkDiscovery(0, true)
	checkDiscovery(2, true)
	// Check exact values, not just counts, for archived data and engagement.
	// Successful archive transitions may change archived_at and the source revision; failed/no-op writes preserve the entire snapshot.
	readState := func(includeArchive, includeVersion bool) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'source',(SELECT CASE WHEN $3 AND $6 THEN to_jsonb(p) WHEN $3 THEN to_jsonb(p)-'version' ELSE to_jsonb(p)-ARRAY['archived_at','version'] END FROM posts p WHERE id=$1),
 'repost',(SELECT to_jsonb(p) FROM posts p WHERE id=$2),
 'comments',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY id),'[]') FROM comments c WHERE post_id=$1),
 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY user_id),'[]') FROM post_likes l WHERE post_id=$1),
 'saved',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY user_id),'[]') FROM saved_posts s WHERE post_id=$1),
 'collection',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY collection_id,user_id),'[]') FROM saved_collection_items i WHERE post_id=$1),
 'views',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY viewer_id,view_day),'[]') FROM post_views v WHERE post_id=$1),
 'activity',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM activity_notifications a WHERE post_id=$1),
 'receipts',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY idempotency_key),'[]') FROM feed_create_receipts r WHERE user_id=$4 AND operation=$5))::text`, id, repostID, includeArchive, ids[2], fmt.Sprintf("comment:%d", id), includeVersion).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	snapshot := func(includeArchive bool) string { return readState(includeArchive, includeArchive) }
	version := func() int64 {
		t.Helper()
		var v int64
		if err := db.QueryRow(ctx, "SELECT version FROM posts WHERE id=$1", id).Scan(&v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1]), authx.UserChannel(ids[2])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	checkEvents := func(want bool, payload ...string) {
		t.Helper()
		expected := `{"type":"travel.updated","conversationId":0,"travelScope":"posts"}`
		if len(payload) > 0 {
			expected = payload[0]
		}
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "archive-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		seen := false
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			if !want || seen || msg.Channel != channels[0] || msg.Payload != expected {
				t.Fatal("unexpected or duplicate archive event")
			}
			seen = true
		}
		if seen != want {
			t.Fatal("missing owner archive event")
		}
	}
	withCommitFault := func(predicate string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("archive_commit_fixture_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture archive commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON posts DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND %s) EXECUTE FUNCTION %s()", name, id, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON posts")
		attempt()
	}
	original := snapshot(true)
	originalContent := readState(true, false)
	originalVersion := version()
	history := snapshot(false)
	before := call(0, "GET", base+"/insights", "", 200)
	call(1, "PUT", base+"/archive", `{"archived":true}`, 404)
	withCommitFault("OLD.archived_at IS NULL AND NEW.archived_at IS NOT NULL", func() {
		call(0, "PUT", base+"/archive", `{"archived":true}`, 503)
		if snapshot(true) != original {
			t.Fatal("failed archive altered durable data")
		}
		call(1, "GET", base, "", 200)
		call(2, "GET", repostPath, "", 200)
		checkCount(1)
		checkDiscovery(2, true)
		checkEvents(false)
	})
	call(0, "PUT", base+"/archive", `{"archived":true}`, 200)
	checkEvents(true)
	archived := snapshot(true)
	if snapshot(false) != history || version() != originalVersion+1 {
		t.Fatal("archive changed engagement history or object revision")
	}
	// Repeating from another real owner session preserves archived_at.
	firstToken := tokens[0]
	tokens[0] = otherToken
	call(0, "PUT", base+"/archive", `{"archived":true}`, 200)
	if snapshot(true) != archived {
		t.Fatal("archive replay changed durable data")
	}
	checkEvents(true)
	call(1, "GET", base, "", 404)
	call(1, "GET", base+"/comments", "", 404)
	call(1, "GET", repostPath, "", 404)
	call(2, "GET", repostPath, "", 404)
	call(1, "PUT", base+"/view", `{"source":"search_share"}`, 404)
	call(1, "POST", base+"/comments", `{"content":"must not be created"}`, 404)
	call(0, "POST", base+"/repost", `{"kind":"quick","content":""}`, 404)
	for actor := range ids {
		for _, path := range []string{"/api/posts", "/api/posts?q=unique%20archive%20fixture", "/api/posts?author=" + names[0], "/api/posts?scope=mine", "/api/posts?scope=following"} {
			if has(call(actor, "GET", path, "", 200), id, repostID) {
				t.Fatalf("archive leaked into %s actor%d", path, actor)
			}
		}
	}
	if has(call(1, "GET", savedPath, "", 200), id) {
		t.Fatal("saved archive leaked")
	}
	checkCount(0)
	checkDiscovery(0, false)
	checkDiscovery(2, false)
	if !has(call(0, "GET", "/api/posts?scope=archived", "", 200), id) || has(call(1, "GET", "/api/posts?scope=archived", "", 200), id) {
		t.Fatal("archive list scope")
	}
	var item post
	if e = json.Unmarshal(call(0, "GET", base, "", 200), &item); e != nil || !item.Archived || len(item.Comments) != 1 {
		t.Fatal("archived owner's post", e)
	}
	if after := call(0, "GET", base+"/insights", "", 200); string(after) != string(before) {
		t.Fatal("stats changed during archive", string(before), string(after))
	}
	withCommitFault("OLD.archived_at IS NOT NULL AND NEW.archived_at IS NULL", func() {
		call(0, "PUT", base+"/archive", `{"archived":false}`, 503)
		if snapshot(true) != archived {
			t.Fatal("failed restore altered archived data")
		}
		call(1, "GET", base, "", 404)
		call(2, "GET", repostPath, "", 404)
		checkCount(0)
		checkDiscovery(2, false)
		checkEvents(false)
	})
	call(0, "PUT", base+"/archive", `{"archived":false}`, 200)
	checkEvents(true)
	if readState(true, false) != originalContent || version() != originalVersion+2 {
		t.Fatal("restore failed to preserve original data or advance revision")
	}
	tokens[0] = firstToken
	if !has(call(1, "GET", savedPath, "", 200), id) {
		t.Fatal("saved membership lost")
	}
	checkCount(1)
	checkDiscovery(2, true)
	call(2, "GET", repostPath, "", 200)
	if has(call(0, "GET", "/api/posts?scope=archived", "", 200), id) {
		t.Fatal("restored still archived")
	}
	if after := call(0, "GET", base+"/insights", "", 200); string(after) != string(before) {
		t.Fatal("stats changed on restore")
	}
	// An in-flight comment has passed the initial visibility check, but
	// must recheck archival under the post lock before inserting anything.
	held, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer held.Rollback(context.Background())
	var holder int
	if err = held.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if tag, err := held.Exec(ctx, "UPDATE posts SET archived_at=NOW() WHERE id=$1 AND archived_at IS NULL", id); err != nil || tag.RowsAffected() != 1 {
		t.Fatal("fixture archive", tag, err)
	}
	const body = `{"content":"queued archive comment"}`
	key := uuid.NewString()
	result := make(chan int, 1)
	go func() { result <- req(2, "POST", base+"/comments", body, key).Code }()
	for {
		var blocked bool
		if err = db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE $1::int=ANY(pg_blocking_pids(pid)) AND query LIKE 'SELECT p.comments_enabled FROM posts p%')`, holder).Scan(&blocked); err != nil {
			t.Fatal(err)
		}
		if blocked {
			break
		}
		select {
		case status := <-result:
			t.Fatalf("comment bypassed archive lock: %d", status)
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		case <-time.After(5 * time.Millisecond):
		}
	}
	if err = held.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case status := <-result:
		if status != 404 {
			t.Fatalf("queued comment after archive: %d", status)
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	checkEvents(false)
	if snapshot(false) != history || version() != originalVersion+3 {
		t.Fatal("rejected queued comment changed engagement, receipt or revision")
	}
	call(2, "GET", base, "", 404)
	call(2, "GET", repostPath, "", 404)
	checkCount(0)
	call(0, "PUT", base+"/archive", `{"archived":false}`, 200)
	checkEvents(true)
	if readState(true, false) != originalContent || version() != originalVersion+4 {
		t.Fatal("archive race restoration lost original state or revision")
	}
	call(2, "POST", base+"/comments", body, 201, key)
	checkEvents(true, `{"type":"feed.notification.updated","conversationId":0}`)
	var comments, receipts, notifications int
	if err = db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM comments WHERE post_id=$1 AND user_id=$2 AND content='queued archive comment'),
 (SELECT count(*) FROM feed_create_receipts r JOIN comments c ON c.id=r.resource_id WHERE r.user_id=$2 AND r.operation=$3 AND r.idempotency_key=$4 AND c.post_id=$1 AND c.user_id=$2),
 (SELECT count(*) FROM activity_notifications a JOIN comments c ON c.id=a.comment_id WHERE a.post_id=$1 AND a.user_id=$5 AND a.actor_id=$2 AND a.kind='comment' AND c.content='queued archive comment')`, id, ids[2], fmt.Sprintf("comment:%d", id), key, ids[0]).Scan(&comments, &receipts, &notifications); err != nil || comments != 1 || receipts != 1 || notifications != 1 {
		t.Fatal("retry did not create exactly one comment, receipt and notice", comments, receipts, notifications, err)
	}
	retried := snapshot(true)
	retriedContent := readState(true, false)
	retriedVersion := version()
	call(2, "POST", base+"/comments", body, 201, key)
	checkEvents(false)
	if snapshot(true) != retried {
		t.Fatal("duplicate retry changed durable state")
	}

	// Reposts take a shared lock on the source; both forms must recheck
	// archival after the pending source update commits.
	repostSnapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'reposts',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM posts p WHERE repost_of=$1),
 'mentions',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY m.post_id,m.user_id,m.kind),'[]') FROM post_mentions m JOIN posts p ON p.id=m.post_id WHERE p.repost_of=$1))::text`, id).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	oldReposts := repostSnapshot()
	oldEngagement := snapshot(false)
	archiveTx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer archiveTx.Rollback(context.Background())
	if err = archiveTx.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if tag, err := archiveTx.Exec(ctx, "UPDATE posts SET archived_at=NOW() WHERE id=$1 AND archived_at IS NULL", id); err != nil || tag.RowsAffected() != 1 {
		t.Fatal("fixture archive before repost", tag, err)
	}
	const quickBody = `{"kind":"quick","content":""}`
	const quoteBody = `{"kind":"quote","content":"queued quote"}`
	repostResults := make(chan int, 2)
	for _, body := range []string{quickBody, quoteBody} {
		go func(body string) { repostResults <- req(2, "POST", base+"/repost", body).Code }(body)
	}
	for {
		select {
		case status := <-repostResults:
			t.Fatalf("repost bypassed archive lock: %d", status)
		default:
		}
		var waiters int
		if err = db.QueryRow(ctx, `SELECT count(*) FROM pg_stat_activity WHERE $1::int=ANY(pg_blocking_pids(pid)) AND query LIKE 'SELECT p.user_id FROM posts p%'`, holder).Scan(&waiters); err != nil {
			t.Fatal(err)
		}
		if waiters == 2 {
			break
		}
		select {
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		case <-time.After(5 * time.Millisecond):
		}
	}
	if err = archiveTx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	for range 2 {
		select {
		case status := <-repostResults:
			if status != 404 {
				t.Fatalf("queued repost after archive: %d", status)
			}
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		}
	}
	checkEvents(false)
	if repostSnapshot() != oldReposts || snapshot(false) != oldEngagement || version() != retriedVersion+1 {
		t.Fatal("rejected reposts changed original rows, engagement or mentions")
	}
	call(2, "GET", repostPath, "", 404)
	call(0, "PUT", base+"/archive", `{"archived":false}`, 200)
	checkEvents(true)
	if repostSnapshot() != oldReposts || readState(true, false) != retriedContent || version() != retriedVersion+2 {
		t.Fatal("restore after queued repost lost original state")
	}
	call(2, "POST", base+"/repost", quickBody, 201)
	checkEvents(true, `{"type":"feed.notification.updated","conversationId":0}`)
	quickState := repostSnapshot()
	call(2, "POST", base+"/repost", quickBody, 200)
	checkEvents(false)
	if repostSnapshot() != quickState {
		t.Fatal("duplicate quick repost changed durable rows")
	}
	call(2, "POST", base+"/repost", quoteBody, 201)
	checkEvents(true, `{"type":"feed.notification.updated","conversationId":0}`)
	var quickCount, quoteCount, mentionCount int
	if err = db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM posts WHERE repost_of=$1 AND user_id=$2 AND repost_kind='quick' AND content=''),
 (SELECT count(*) FROM posts WHERE repost_of=$1 AND user_id=$2 AND repost_kind='quote' AND content='queued quote'),
 (SELECT count(*) FROM post_mentions m JOIN posts p ON p.id=m.post_id WHERE p.repost_of=$1 AND p.user_id=$2 AND m.user_id=$3 AND (p.repost_kind='quick' AND m.kind='repost' OR p.repost_kind='quote' AND m.kind='quote'))`, id, ids[2], ids[0]).Scan(&quickCount, &quoteCount, &mentionCount); err != nil || quickCount != 1 || quoteCount != 1 || mentionCount != 2 {
		t.Fatal("repost retry rows incorrect", quickCount, quoteCount, mentionCount, err)
	}
	if snapshot(false) != oldEngagement || version() != retriedVersion+2 {
		t.Fatal("repost retry changed preserved source or previous engagement")
	}

}
