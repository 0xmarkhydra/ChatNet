package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPostCommitRecoveryIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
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
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, sql, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var users [3]int64
	var names, tokens [3]string
	stamp := time.Now().UnixNano()
	for i := range users {
		names[i] = fmt.Sprintf("post_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], err = authx.Sign("post-recovery-fixture", users[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", users[0], users[1])
	// Rate keys can span a time bucket boundary; only clean the newly allocated actor's keys.
	for _, ratePattern := range []string{
		fmt.Sprintf("chatnet:rate:feed:post:*:%d", users[0]),
		fmt.Sprintf("chatnet:rate:feed:repost:*:%d", users[1]),
		fmt.Sprintf("chatnet:rate:feed:repost:*:%d", users[2]),
	} {
		initial := rdb.Scan(ctx, 0, ratePattern, 100).Iterator()
		if initial.Next(ctx) || initial.Err() != nil {
			t.Fatal("fixture rate keys already exist or cannot be checked", initial.Err())
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			it := rdb.Scan(cleanup, 0, ratePattern, 100).Iterator()
			var keys []string
			for it.Next(cleanup) {
				keys = append(keys, it.Val())
			}
			if err := it.Err(); err != nil {
				t.Error(err)
				return
			}
			if len(keys) != 0 {
				if err := rdb.Del(cleanup, keys...).Err(); err != nil {
					t.Error(err)
				}
			}
		})
	}
	const bucket = "post-recovery-fixture"
	key := fmt.Sprintf("chatnet/feed/%d/recovery.png", users[0])
	ref := "s3://" + bucket + "/" + key
	var heads atomic.Int32
	mock := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodHead || r.URL.Path != "/"+bucket+"/"+key || r.URL.Query().Get("X-Amz-Signature") == "" {
			t.Error("unexpected fixture storage access")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		heads.Add(1)
		w.Header().Set("Content-Type", "image/png")
		w.Header().Set("Content-Length", "7")
	}))
	defer mock.Close()
	t.Setenv("S3_ENDPOINT", mock.URL)
	t.Setenv("S3_BUCKET", bucket)
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture-access")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture-secret")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	s := &server{db: db, redis: rdb, storage: objectstore.NewFromEnv()}
	content := fmt.Sprintf("👥 Cùng với @%s, @%s\nPhục hồi bài đăng 🧳", names[1], names[2])
	const idempotency = "post_recovery_0123456789abcdef"
	body := fmt.Sprintf(`{"content":%q,"visibility":"friends","attachments":[{"storageRef":%q,"name":"recovery.png"}]}`, content, ref)
	call := func(t *testing.T, actor int, method, path, payload, postID string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(payload)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		var handler http.HandlerFunc
		r.SetPathValue("id", postID)
		switch {
		case method == http.MethodPost && path == "/api/posts":
			r.Header.Set("Idempotency-Key", idempotency)
			handler = s.create
		case method == http.MethodPost && strings.HasSuffix(path, "/repost"):
			handler = s.createRepost
		case method == http.MethodPatch:
			handler = s.editPost
		case method == http.MethodDelete && strings.HasSuffix(path, "/repost"):
			handler = s.removeRepost
		case method == http.MethodDelete:
			handler = s.deletePost
		case path == "/api/feed/mentions":
			handler = s.listPostMentions
		default:
			handler = s.detailPost
		}
		w := httptest.NewRecorder()
		authx.Middleware("post-recovery-fixture", handler).ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("request actor=%d method=%s HTTP%d want%d", actor, method, w.Code, want)
		}
		return w.Body.Bytes()
	}
	var channels [3]<-chan *redis.Message
	for i, user := range users {
		sub := rdb.Subscribe(ctx, authx.UserChannel(user))
		defer sub.Close()
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	const postEvent = `{"type":"travel.updated","conversationId":0,"travelScope":"posts"}`
	const mentionEvent = `{"type":"feed.notification.updated","conversationId":0}`
	checkEvents := func(t *testing.T, expected [3]string) {
		t.Helper()
		for i, user := range users {
			marker := fmt.Sprintf("post-recovery-%d-%d-%d", stamp, i, time.Now().UnixNano())
			deadline, stop := context.WithTimeout(ctx, 3*time.Second)
			if n, err := rdb.Publish(deadline, authx.UserChannel(user), marker).Result(); err != nil || n < 1 {
				stop()
				t.Fatal("marker publish failed", err)
			}
			count := 0
		read:
			for {
				select {
				case item, ok := <-channels[i]:
					if !ok || item == nil {
						stop()
						t.Fatal("fixture channel closed")
					}
					if item.Payload == marker {
						break read
					}
					if item.Payload != expected[i] || expected[i] == "" {
						stop()
						t.Fatalf("unexpected invalidation actor %d", i)
					}
					count++
				case <-deadline.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			want := 0
			if expected[i] != "" {
				want = 1
			}
			if count != want {
				t.Fatalf("invalidation actor=%d count=%d want=%d", i, count, want)
			}
		}
	}
	checkState := func(t *testing.T, want int, id int64) {
		t.Helper()
		var posts, attached, mentions, receipts, exactAttachments, exactMentions, exactReceipts int
		if err := db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM posts WHERE user_id=$1),
 (SELECT count(*) FROM post_attachments a JOIN posts p ON p.id=a.post_id WHERE p.user_id=$1),
 (SELECT count(*) FROM post_mentions m JOIN posts p ON p.id=m.post_id WHERE p.user_id=$1),
 (SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND operation='post'),
 (SELECT count(*) FROM post_attachments WHERE post_id=$2 AND storage_ref=$3 AND original_name='recovery.png' AND content_type='image/png' AND size_bytes=7 AND position=0),
 (SELECT count(*) FROM post_mentions WHERE post_id=$2 AND user_id=$4),
 (SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND operation='post' AND idempotency_key=$5 AND resource_id=$2 AND octet_length(request_hash)=32)`, users[0], id, ref, users[1], idempotency).Scan(&posts, &attached, &mentions, &receipts, &exactAttachments, &exactMentions, &exactReceipts); err != nil || posts != want || attached != want || mentions != want || receipts != want || exactAttachments != want || exactMentions != want || exactReceipts != want {
			t.Fatalf("post/attachment/mention/receipt=%d/%d/%d/%d exact=%d/%d/%d want=%d err=%v", posts, attached, mentions, receipts, exactAttachments, exactMentions, exactReceipts, want, err)
		}
	}
	t.Run("deferred commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("post_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture post commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON posts DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", ident, users[0], ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON posts")
		call(t, 0, http.MethodPost, "/api/posts", body, "", http.StatusInternalServerError)
		checkState(t, 0, 0)
		checkEvents(t, [3]string{})
	})
	if t.Failed() {
		return
	}
	var result post
	if err = json.Unmarshal(call(t, 0, http.MethodPost, "/api/posts", body, "", http.StatusCreated), &result); err != nil || result.ID <= 0 || result.Content != content || result.Visibility != "friends" || len(result.Attachments) != 1 {
		t.Fatal("retry did not return the post and attachment", err)
	}
	checkState(t, 1, result.ID)
	checkEvents(t, [3]string{postEvent, mentionEvent})
	var replay post
	if err = json.Unmarshal(call(t, 0, http.MethodPost, "/api/posts", body, "", http.StatusCreated), &replay); err != nil || replay.ID != result.ID || len(replay.Attachments) != 1 {
		t.Fatal("replay did not return original post and attachment", err)
	}
	call(t, 0, http.MethodPost, "/api/posts", strings.Replace(body, "Phục hồi", "Thay đổi", 1), "", http.StatusConflict)
	checkState(t, 1, result.ID)
	checkEvents(t, [3]string{})
	if heads.Load() != 2 {
		t.Fatalf("HEAD count=%d want two initial/retry, no replay or conflict access", heads.Load())
	}
	id := fmt.Sprint(result.ID)
	call(t, 1, http.MethodGet, "/api/posts/"+id, "", id, http.StatusOK)
	call(t, 2, http.MethodGet, "/api/posts/"+id, "", id, http.StatusNotFound)
	t.Log("commit fault rolled back post, attachment, mention and receipt; retry emitted once and outsider denied")

	// Use the same real post and synthetic friend/outsider fixture to test
	// the repost graph, avoiding a second migration and storage setup.
	t.Run("repost graph recovery", func(t *testing.T) {
		sourcePath := "/api/posts/" + id
		repostPath := sourcePath + "/repost"
		readPost := func(t *testing.T, raw []byte) post {
			t.Helper()
			var p post
			if json.Unmarshal(raw, &p) != nil || p.ID <= 0 {
				t.Fatal("invalid post projection")
			}
			return p
		}
		snapshot := func(t *testing.T, ids []int64) string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, `WITH graph AS (SELECT id FROM posts WHERE id=ANY($1::bigint[]) OR repost_of=$2)
			 SELECT jsonb_build_object(
			 'posts',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY id),'[]') FROM posts p WHERE id IN (SELECT id FROM graph)),
			 'attachments',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM post_attachments a WHERE post_id IN (SELECT id FROM graph)),
			 'mentions',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]') FROM post_mentions m WHERE post_id IN (SELECT id FROM graph)),
			 'saves',(SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY post_id,user_id),'[]') FROM saved_posts x WHERE post_id IN (SELECT id FROM graph)),
			 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY post_id,user_id),'[]') FROM post_likes x WHERE post_id IN (SELECT id FROM graph)),
			 'comments',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY id),'[]') FROM comments c WHERE post_id IN (SELECT id FROM graph)),
			 'receipts',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY operation,idempotency_key),'[]') FROM feed_create_receipts r WHERE user_id=$3))::text`, ids, result.ID, users[0]).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		fault := func(t *testing.T, table, event, predicate string) {
			t.Helper()
			ident := pgx.Identifier{fmt.Sprintf("repost_recovery_%d", stamp)}.Sanitize()
			exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture repost commit fault'; END $$")
			cleanupSQL(t, "DROP FUNCTION "+ident+"()")
			exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
			cleanupSQL(t, "DROP TRIGGER "+ident+" ON "+table)
		}
		notices := func(t *testing.T, actor, want int) {
			t.Helper()
			var items []postMention
			if json.Unmarshal(call(t, actor, http.MethodGet, "/api/feed/mentions", "", "", 200), &items) != nil || len(items) != want {
				t.Fatalf("actor %d inbox count=%d want=%d", actor, len(items), want)
			}
		}
		graphIDs := []int64{result.ID}
		var repostIDs []int64
		notices(t, 0, 0)
		notices(t, 1, 1)
		notices(t, 2, 0)
		call(t, 2, http.MethodPost, repostPath, `{"kind":"quick"}`, id, 404)
		checkEvents(t, [3]string{})
		for _, c := range []struct{ kind, payload, notice string }{
			{"quick", `{"kind":"quick"}`, "repost"},
			{"quote", `{"kind":"quote","content":"Đi cùng nhau 🧳"}`, "quote"},
		} {
			before := snapshot(t, graphIDs)
			t.Run(c.kind+" commit failure", func(t *testing.T) {
				fault(t, "posts", "INSERT", fmt.Sprintf("NEW.repost_of=%d AND NEW.user_id=%d", result.ID, users[1]))
				call(t, 1, http.MethodPost, repostPath, c.payload, id, 500)
				if snapshot(t, graphIDs) != before {
					t.Fatal("failed repost changed graph or mentions")
				}
				notices(t, 0, len(repostIDs))
				checkEvents(t, [3]string{})
			})
			t.Run(c.kind+" notice commit failure", func(t *testing.T) {
				fault(t, "post_mentions", "INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.kind='%s'", users[0], c.notice))
				call(t, 1, http.MethodPost, repostPath, c.payload, id, 500)
				if snapshot(t, graphIDs) != before {
					t.Fatal("failed repost notification changed graph")
				}
				notices(t, 0, len(repostIDs))
				checkEvents(t, [3]string{})
			})
			if t.Failed() {
				return
			}
			created := readPost(t, call(t, 1, http.MethodPost, repostPath, c.payload, id, 201))
			if created.RepostCount != len(repostIDs)+1 || created.MyRepostID <= 0 {
				t.Fatal("repost count or quick identifier mismatch")
			}
			var rid int64
			if err := db.QueryRow(ctx, "SELECT id FROM posts WHERE repost_of=$1 AND user_id=$2 AND repost_kind=$3", result.ID, users[1], c.kind).Scan(&rid); err != nil {
				t.Fatal(err)
			}
			graphIDs = append(graphIDs, rid)
			repostIDs = append(repostIDs, rid)
			var n int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM post_mentions WHERE post_id=$1 AND user_id=$2 AND kind=$3", rid, users[0], c.notice).Scan(&n); err != nil || n != 1 {
				t.Fatal("expected exactly one durable repost notice", err)
			}
			checkEvents(t, [3]string{mentionEvent})
			notices(t, 0, len(repostIDs))
			notices(t, 2, 0)
			repostID := fmt.Sprint(rid)
			rp := readPost(t, call(t, 1, http.MethodGet, "/api/posts/"+repostID, "", repostID, 200))
			if rp.OriginalPost == nil || rp.OriginalPost.ID != result.ID || rp.OriginalPost.Content != content || len(rp.OriginalPost.Attachments) != 1 || rp.RepostKind != c.kind {
				t.Fatal("repost source or attachment mismatch")
			}
			call(t, 2, http.MethodGet, "/api/posts/"+repostID, "", repostID, 404)
			if c.kind == "quick" {
				beforeReplay := snapshot(t, graphIDs)
				call(t, 1, http.MethodPost, repostPath, c.payload, id, 200)
				if snapshot(t, graphIDs) != beforeReplay {
					t.Fatal("quick replay changed persisted graph")
				}
				checkEvents(t, [3]string{})
			}
		}
		// Include durable user interaction rows and an unrelated post to check
		// the full cascade, not only the original and repost IDs.
		for _, pid := range graphIDs {
			exec(t, "INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2)", pid, users[1])
			exec(t, "INSERT INTO post_likes(post_id,user_id) VALUES($1,$2)", pid, users[1])
			exec(t, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'fixture comment')", pid, users[1])
		}
		// Undo a quick repost without deleting the quote or original. Check both
		// the parent deletion and its durable notification cascade at commit.
		quickID, quoteID := repostIDs[0], repostIDs[1]
		quickPath := fmt.Sprintf("/api/posts/%d", quickID)
		beforeUndo := snapshot(t, graphIDs)
		for _, tc := range []struct{ table, predicate string }{
			{"posts", fmt.Sprintf("OLD.id=%d", quickID)},
			{"post_mentions", fmt.Sprintf("OLD.post_id=%d", quickID)},
		} {
			t.Run("quick undo "+tc.table+" commit failure", func(t *testing.T) {
				fault(t, tc.table, "DELETE", tc.predicate)
				call(t, 1, http.MethodDelete, repostPath, "", id, 500)
				if snapshot(t, graphIDs) != beforeUndo {
					t.Fatal("failed undo changed graph or engagement")
				}
				call(t, 1, http.MethodGet, quickPath, "", fmt.Sprint(quickID), 200)
				notices(t, 0, 2)
				checkEvents(t, [3]string{})
			})
		}
		if t.Failed() {
			return
		}
		// An unrelated user can undo only their own quick repost.
		call(t, 2, http.MethodDelete, repostPath, "", id, 204)
		if snapshot(t, graphIDs) != beforeUndo {
			t.Fatal("foreign undo changed graph")
		}
		checkEvents(t, [3]string{})
		call(t, 1, http.MethodDelete, repostPath, "", id, 204)
		call(t, 1, http.MethodGet, quickPath, "", fmt.Sprint(quickID), 404)
		notices(t, 0, 1)
		checkEvents(t, [3]string{})
		var old, remaining map[string][]json.RawMessage
		if json.Unmarshal([]byte(beforeUndo), &old) != nil ||
			json.Unmarshal([]byte(snapshot(t, graphIDs)), &remaining) != nil {
			t.Fatal("invalid graph snapshot")
		}
		for table, rows := range old {
			column := "post_id"
			if table == "posts" {
				column = "id"
			}
			var want []json.RawMessage
			for _, row := range rows {
				var fields map[string]json.RawMessage
				if json.Unmarshal(row, &fields) != nil {
					t.Fatal("invalid graph row")
				}
				if string(fields[column]) != fmt.Sprint(quickID) {
					want = append(want, row)
				}
			}
			wantJSON, _ := json.Marshal(want)
			gotJSON, _ := json.Marshal(remaining[table])
			if len(want) != len(remaining[table]) || (len(want) != 0 && string(wantJSON) != string(gotJSON)) {
				t.Fatalf("undo changed unrelated rows in %s", table)
			}
		}
		afterUndo := snapshot(t, graphIDs)
		call(t, 1, http.MethodDelete, repostPath, "", id, 204)
		if snapshot(t, graphIDs) != afterUndo {
			t.Fatal("undo replay changed graph")
		}
		checkEvents(t, [3]string{})
		// Restore a fresh quick repost so the existing source-delete cascade
		// still covers both repost kinds and their dependent rows.
		restored := readPost(t, call(t, 1, http.MethodPost, repostPath, `{"kind":"quick"}`, id, 201))
		if restored.MyRepostID <= 0 || restored.MyRepostID == quickID || restored.RepostCount != 2 {
			t.Fatal("recreated quick repost did not get a new identity")
		}
		checkEvents(t, [3]string{mentionEvent})
		notices(t, 0, 2)
		graphIDs = []int64{result.ID, restored.MyRepostID, quoteID}
		exec(t, "INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2)", restored.MyRepostID, users[1])
		exec(t, "INSERT INTO post_likes(post_id,user_id) VALUES($1,$2)", restored.MyRepostID, users[1])
		exec(t, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'fixture comment')", restored.MyRepostID, users[1])
		var unrelatedID int64
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content) VALUES($1,'unrelated fixture') RETURNING id", users[2]).Scan(&unrelatedID); err != nil {
			t.Fatal(err)
		}
		// Snapshot the unrelated post independently.
		var unrelatedRaw string
		if err := db.QueryRow(ctx, "SELECT to_jsonb(p)::text FROM posts p WHERE id=$1", unrelatedID).Scan(&unrelatedRaw); err != nil {
			t.Fatal(err)
		}
		before := snapshot(t, graphIDs)
		t.Run("source delete commit failure", func(t *testing.T) {
			fault(t, "posts", "DELETE", fmt.Sprintf("OLD.id=%d", result.ID))
			call(t, 0, http.MethodDelete, sourcePath, "", id, 500)
			if snapshot(t, graphIDs) != before {
				t.Fatal("failed delete changed original, reposts or interactions")
			}
			for _, pid := range graphIDs {
				pidstr := fmt.Sprint(pid)
				call(t, 1, http.MethodGet, "/api/posts/"+pidstr, "", pidstr, 200)
				call(t, 2, http.MethodGet, "/api/posts/"+pidstr, "", pidstr, 404)
			}
			notices(t, 0, 2)
			notices(t, 1, 1)
			checkEvents(t, [3]string{})
		})
		if t.Failed() {
			return
		}
		call(t, 1, http.MethodDelete, sourcePath, "", id, 404)
		if snapshot(t, graphIDs) != before {
			t.Fatal("non-owner changed graph")
		}
		checkEvents(t, [3]string{})
		call(t, 0, http.MethodDelete, sourcePath, "", id, 204)
		checkEvents(t, [3]string{postEvent})
		notices(t, 0, 0)
		notices(t, 1, 0)
		notices(t, 2, 0)
		for _, pid := range graphIDs {
			pidstr := fmt.Sprint(pid)
			call(t, 0, http.MethodGet, "/api/posts/"+pidstr, "", pidstr, 404)
			call(t, 1, http.MethodGet, "/api/posts/"+pidstr, "", pidstr, 404)
		}
		for _, table := range []string{"posts", "post_attachments", "post_mentions", "saved_posts", "post_likes", "comments"} {
			column := "post_id"
			if table == "posts" {
				column = "id"
			}
			var n int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM "+table+" WHERE "+column+"=ANY($1::bigint[])", graphIDs).Scan(&n); err != nil || n != 0 {
				t.Fatalf("cascade left rows in %s", table)
			}
		}
		var receipts int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND operation='post' AND idempotency_key=$2 AND resource_id=$3", users[0], idempotency, result.ID).Scan(&receipts); err != nil || receipts != 1 {
			t.Fatal("deleted post lost its idempotency receipt")
		}
		call(t, 0, http.MethodPost, "/api/posts", body, "", 404)
		call(t, 0, http.MethodDelete, sourcePath, "", id, 404)
		call(t, 1, http.MethodPost, repostPath, `{"kind":"quick"}`, id, 404)
		checkEvents(t, [3]string{})
		var unrelatedAfter string
		if err := db.QueryRow(ctx, "SELECT to_jsonb(p)::text FROM posts p WHERE id=$1", unrelatedID).Scan(&unrelatedAfter); err != nil || unrelatedAfter != unrelatedRaw {
			t.Fatal("unrelated post changed", err)
		}
		var newRows int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM posts WHERE user_id=ANY($1::bigint[])", users[:2]).Scan(&newRows); err != nil || newRows != 0 || heads.Load() != 2 {
			t.Fatal("replay resurrected deleted post or contacted storage", err)
		}
	})
	// Reuse the same authenticated actors and Redis observers for an independent
	// visibility/location/mention edit lifecycle after the previous graph is gone.
	t.Run("post visibility edit recovery", func(t *testing.T) {
		var postID int64
		originalContent := "👥 Cùng với @" + names[1] + "\nPublic trip"
		oldLocation := testLocationJSON(1200, time.Now().Add(-time.Hour))
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,place_id,publish_location) VALUES($1,$2,'public','vn-01',$3::jsonb) RETURNING id", users[0], originalContent, oldLocation).Scan(&postID); err != nil {
			t.Fatal(err)
		}
		exec(t, "INSERT INTO post_mentions(post_id,user_id) VALUES($1,$2)", postID, users[1])
		exec(t, "INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2)", postID, users[1])
		exec(t, "INSERT INTO post_likes(post_id,user_id) VALUES($1,$2)", postID, users[1])
		exec(t, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'keep this comment')", postID, users[1])
		postIDString := fmt.Sprint(postID)
		endpoint := "/api/posts/" + postIDString
		snapshot := func(engagementOnly bool) string {
			t.Helper()
			var state string
			if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
				'post',(SELECT CASE WHEN $2 THEN to_jsonb(p)-'visibility'-'publish_location'-'place_id'-'updated_at'-'content'-'background'-'version' ELSE to_jsonb(p) END FROM posts p WHERE id=$1),
				'mentions',CASE WHEN $2 THEN NULL ELSE (SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]') FROM post_mentions m WHERE post_id=$1) END,
				'comments',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY id),'[]') FROM comments c WHERE post_id=$1),
				'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY user_id),'[]') FROM post_likes l WHERE post_id=$1),
				'saves',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY user_id),'[]') FROM saved_posts s WHERE post_id=$1))::text`, postID, engagementOnly).Scan(&state); err != nil {
				t.Fatal(err)
			}
			return state
		}
		read := func(actor, status int) post {
			t.Helper()
			raw := call(t, actor, "GET", endpoint, "", postIDString, status)
			var p post
			if status == 200 && json.Unmarshal(raw, &p) != nil {
				t.Fatal("invalid post response")
			}
			return p
		}
		check := func(visible bool, wantContent string, accuracy float64) {
			t.Helper()
			for i := range users {
				if !visible && i != 0 {
					read(i, 404)
					continue
				}
				p := read(i, 200)
				if p.ID != postID || p.Content != wantContent {
					t.Fatal("post projection changed unexpectedly")
				}
				if visible && (p.Visibility != "public" || p.PublishLocation == nil || p.PublishLocation.Accuracy == nil || *p.PublishLocation.Accuracy != accuracy || p.Place == nil) {
					t.Fatal("public location or place missing")
				}
				if !visible && (p.Visibility != "private" || p.PublishLocation != nil || p.Place != nil) {
					t.Fatal("private post disclosed location")
				}
			}
			for i := range users {
				var v []postMention
				if err := json.Unmarshal(call(t, i, "GET", "/api/feed/mentions", "", "", 200), &v); err != nil {
					t.Fatal(err)
				}
				want := 0
				if visible && i == 1 {
					want = 1
				}
				if len(v) != want || want == 1 && (v[0].PostID != postID || v[0].Kind != "mention") {
					t.Fatalf("wrong inbox for actor %d", i)
				}
			}
		}
		fault := func(table, op, predicate, payload string, visible bool, priorContent string, priorAccuracy float64) {
			t.Helper()
			before := snapshot(false)
			ident := pgx.Identifier{fmt.Sprintf("post_visibility_fault_%d", postID)}.Sanitize()
			exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture visibility commit fault'; END $$")
			defer exec(t, "DROP FUNCTION "+ident+"()")
			exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, op, table, predicate, ident))
			defer exec(t, "DROP TRIGGER "+ident+" ON "+table)
			call(t, 0, "PATCH", endpoint, payload, postIDString, 500)
			if snapshot(false) != before {
				t.Fatal("failed edit changed durable post, mention or engagement")
			}
			check(visible, priorContent, priorAccuracy)
			checkEvents(t, [3]string{})
		}
		check(true, originalContent, 1200)
		engagement := snapshot(true)
		version := func() int64 {
			t.Helper()
			var v int64
			if err := db.QueryRow(ctx, "SELECT version FROM posts WHERE id=$1", postID).Scan(&v); err != nil {
				t.Fatal(err)
			}
			return v
		}
		originalVersion := version()
		const hidden = "Private trip"
		privateBody := `{"content":"Private trip","visibility":"private"}`
		fault("posts", "UPDATE", fmt.Sprintf("NEW.id=%d", postID), privateBody, true, originalContent, 1200)
		fault("post_mentions", "DELETE", fmt.Sprintf("OLD.post_id=%d", postID), privateBody, true, originalContent, 1200)
		before := snapshot(false)
		call(t, 1, "PATCH", endpoint, privateBody, postIDString, 404)
		if snapshot(false) != before {
			t.Fatal("foreign edit changed post")
		}
		checkEvents(t, [3]string{})
		call(t, 0, "PATCH", endpoint, privateBody, postIDString, 200)
		checkEvents(t, [3]string{postEvent})
		check(false, hidden, 0)
		var cleared bool
		if err := db.QueryRow(ctx, "SELECT publish_location IS NULL AND place_id IS NULL FROM posts WHERE id=$1", postID).Scan(&cleared); err != nil || !cleared || engagement != snapshot(true) || version() != originalVersion+1 {
			t.Fatal("privacy edit removed engagement or retained location", err)
		}
		freshContent := "👥 Cùng với @" + names[1] + "\nNew public trip"
		publicBody := fmt.Sprintf(`{"content":%q,"visibility":"public","placeId":"vn-01","publishLocation":%s}`, freshContent, testLocationJSON(5, time.Now()))
		before = snapshot(false)
		call(t, 0, "PATCH", endpoint, fmt.Sprintf(`{"content":%q,"visibility":"public"}`, freshContent), postIDString, 400)
		if snapshot(false) != before {
			t.Fatal("invalid fresh location changed private post")
		}
		checkEvents(t, [3]string{})
		fault("posts", "UPDATE", fmt.Sprintf("NEW.id=%d", postID), publicBody, false, hidden, 0)
		fault("post_mentions", "INSERT", fmt.Sprintf("NEW.post_id=%d", postID), publicBody, false, hidden, 0)
		call(t, 0, "PATCH", endpoint, publicBody, postIDString, 200)
		checkEvents(t, [3]string{postEvent, mentionEvent})
		check(true, freshContent, 5)
		if engagement != snapshot(true) || version() != originalVersion+2 {
			t.Fatal("republishing changed existing engagement")
		}
		before = snapshot(false)
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if snapshot(false) != before {
			t.Fatal("migration replay changed republished post")
		}
		checkEvents(t, [3]string{})
	})
}
