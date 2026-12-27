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
	ratePattern := fmt.Sprintf("chatnet:rate:feed:post:*:%d", users[0])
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
		var handler http.HandlerFunc = s.create
		if method == http.MethodPost {
			r.Header.Set("Idempotency-Key", idempotency)
		} else {
			r.SetPathValue("id", postID)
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
	checkEvents := func(t *testing.T, success bool) {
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
					expected := ""
					if i == 0 {
						expected = `{"type":"travel.updated","conversationId":0,"travelScope":"posts"}`
					} else if i == 1 {
						expected = `{"type":"feed.notification.updated","conversationId":0}`
					}
					if !success || item.Payload != expected {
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
			if success && i < 2 {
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
		checkEvents(t, false)
	})
	if t.Failed() {
		return
	}
	var result post
	if err = json.Unmarshal(call(t, 0, http.MethodPost, "/api/posts", body, "", http.StatusCreated), &result); err != nil || result.ID <= 0 || result.Content != content || result.Visibility != "friends" || len(result.Attachments) != 1 {
		t.Fatal("retry did not return the post and attachment", err)
	}
	checkState(t, 1, result.ID)
	checkEvents(t, true)
	var replay post
	if err = json.Unmarshal(call(t, 0, http.MethodPost, "/api/posts", body, "", http.StatusCreated), &replay); err != nil || replay.ID != result.ID || len(replay.Attachments) != 1 {
		t.Fatal("replay did not return original post and attachment", err)
	}
	call(t, 0, http.MethodPost, "/api/posts", strings.Replace(body, "Phục hồi", "Thay đổi", 1), "", http.StatusConflict)
	checkState(t, 1, result.ID)
	checkEvents(t, false)
	if heads.Load() != 2 {
		t.Fatalf("HEAD count=%d want two initial/retry, no replay or conflict access", heads.Load())
	}
	id := fmt.Sprint(result.ID)
	call(t, 1, http.MethodGet, "/api/posts/"+id, "", id, http.StatusOK)
	call(t, 2, http.MethodGet, "/api/posts/"+id, "", id, http.StatusNotFound)
	t.Log("commit fault rolled back post, attachment, mention and receipt; retry emitted once and outsider denied")
}
