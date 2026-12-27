package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Reject invalid credentials and keys before touching the database or storage.
func TestFeedCreateIdempotencyHeaderGuard(t *testing.T) {
	srv := &server{}
	token, err := authx.Sign("test", 1, "guard", "Guard")
	if err != nil {
		t.Fatal(err)
	}
	handlers := []struct {
		path    string
		handler http.HandlerFunc
	}{
		{"/api/posts", srv.create},
		{"/api/posts/1/comments", srv.addComment},
		{"/api/stories", srv.createStory},
	}
	cases := []struct {
		name string
		keys []string
		auth bool
		want int
	}{
		{"missing auth", []string{"valid_0123456789abcdef"}, false, http.StatusUnauthorized},
		{"empty key", []string{""}, true, http.StatusBadRequest},
		{"short key", []string{"short"}, true, http.StatusBadRequest},
		{"repeated key", []string{"valid_0123456789abcdef", "valid_0123456789abcdef"}, true, http.StatusBadRequest},
		{"combined keys", []string{"valid_0123456789abcdef,valid_9876543210abcdef"}, true, http.StatusBadRequest},
	}
	for _, endpoint := range handlers {
		for _, tc := range cases {
			t.Run(endpoint.path+"/"+tc.name, func(t *testing.T) {
				req := httptest.NewRequest(http.MethodPost, endpoint.path, strings.NewReader(`{}`))
				for _, key := range tc.keys {
					req.Header.Add("Idempotency-Key", key)
				}
				if tc.auth {
					req.Header.Set("Authorization", "Bearer "+token)
				}
				w := httptest.NewRecorder()
				authx.Middleware("test", endpoint.handler).ServeHTTP(w, req)
				if w.Code != tc.want {
					t.Fatalf("status=%d want=%d body=%s", w.Code, tc.want, w.Body.String())
				}
			})
		}
	}
}

const concurrentHTTPPostKey = "concurrent_post_0123456789abcdef"

type receiptInsertTraceKey struct{}
type concurrentReceiptTracer struct {
	ready                         chan struct{}
	started, inserted, conflicted atomic.Int32
}

// Both callers must pass the early receipt lookup and enter the actual INSERT
// before either can commit. This makes the in-transaction replay deterministic.
func (t *concurrentReceiptTracer) TraceQueryStart(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	if !strings.Contains(d.SQL, "INSERT INTO feed_create_receipts") || len(d.Args) != 4 || d.Args[2] != concurrentHTTPPostKey {
		return ctx
	}
	if t.started.Add(1) == 2 {
		close(t.ready)
	}
	select {
	case <-t.ready:
	case <-ctx.Done():
	}
	return context.WithValue(ctx, receiptInsertTraceKey{}, true)
}

func (t *concurrentReceiptTracer) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryEndData) {
	if ctx.Value(receiptInsertTraceKey{}) != true || d.Err != nil {
		return
	}
	switch d.CommandTag.RowsAffected() {
	case 0:
		t.conflicted.Add(1)
	case 1:
		t.inserted.Add(1)
	}
}

func TestFeedCreateIdempotencyHandlersIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to an isolated PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(uri)
	if err != nil {
		t.Fatal(err)
	}
	// Keep the pool small to exercise concurrent replay under contention.
	cfg.MaxConns = 2
	tracer := &concurrentReceiptTracer{ready: make(chan struct{})}
	cfg.ConnConfig.Tracer = tracer
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}

	name := fmt.Sprintf("feed_idempotency_handler_%d", time.Now().UnixNano())
	topicName := "Local Walk " + name
	topicKey := strings.ToLower(topicName)
	defer func() {
		if _, err := db.Exec(context.Background(), "DELETE FROM topics WHERE key=$1", topicKey); err != nil {
			t.Errorf("clean fixture topic: %v", err)
		}
	}()
	var userID int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
       VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", userID)

	token, err := authx.Sign("test", userID, name, name)
	if err != nil {
		t.Fatal(err)
	}
	srv := &server{db: db}
	create := func(handler http.HandlerFunc, path, key, body, postID string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+token)
		if key != "" {
			r.Header.Set("Idempotency-Key", key)
		}
		if postID != "" {
			r.SetPathValue("id", postID)
		}
		w := httptest.NewRecorder()
		authx.Middleware("test", handler).ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("request %s %s: %d want %d: %s", path, key, w.Code, want, w.Body.String())
		}
		return w.Body.Bytes()
	}
	getID := func(raw []byte) int64 {
		t.Helper()
		var result struct {
			ID int64 `json:"id"`
		}
		if err := json.Unmarshal(raw, &result); err != nil {
			t.Fatal(err)
		}
		if result.ID <= 0 {
			t.Fatalf("missing positive created id: %s", raw)
		}
		return result.ID
	}
	assertCount := func(table, where string, id int64, want int) {
		t.Helper()
		var got int
		if err := db.QueryRow(ctx, fmt.Sprintf("SELECT COUNT(*) FROM %s WHERE %s=$1", table, where), id).Scan(&got); err != nil {
			t.Fatal(err)
		}
		if got != want {
			t.Fatalf("%s count = %d, want %d", table, got, want)
		}
	}

	t.Run("legacy clients without key preserve independent create behavior", func(t *testing.T) {
		body := `{"content":"legacy no idempotency header","visibility":"private"}`
		first := getID(create(srv.create, "/api/posts", "", body, "", http.StatusCreated))
		second := getID(create(srv.create, "/api/posts", "", body, "", http.StatusCreated))
		if first == second {
			t.Fatal("legacy create unexpectedly deduplicated")
		}
		assertCount("posts", "id", first, 1)
		assertCount("posts", "id", second, 1)
	})

	t.Run("post same key returns original post without duplicate", func(t *testing.T) {
		const key = "create_post_0123456789abcdef"
		body := `{"content":"idempotent test post","visibility":"private"}`
		first := getID(create(srv.create, "/api/posts", key, body, "", http.StatusCreated))
		second := getID(create(srv.create, "/api/posts", key, body, "", http.StatusCreated))
		if first != second {
			t.Fatalf("Post duplicated: %d != %d", first, second)
		}
		assertCount("posts", "id", first, 1)
		create(srv.create, "/api/posts", key, `{"content":"different post","visibility":"private"}`, "", http.StatusConflict)
		// Original result remains accessible and unchanged after key mismatch.
		assertCount("posts", "id", first, 1)
	})

	t.Run("destination normalization preserves receipt fingerprint", func(t *testing.T) {
		const key = "normalized_post_0123456789abcdef"
		location := testLocationJSON(5, time.Now())
		body := fmt.Sprintf(`{"content":"  fixture caption  ","topic":" #Local   Walk %s ","publishLocation":%s}`, name, location)
		first := create(srv.create, "/api/posts", key, body, "", http.StatusCreated)
		var normalized post
		if err := json.Unmarshal(first, &normalized); err != nil {
			t.Fatal(err)
		}
		if normalized.Content != "fixture caption" || normalized.Visibility != "public" ||
			normalized.Topic != topicName || normalized.TopicKey != topicKey ||
			len(normalized.Topics) != 1 || normalized.Topics[0] != topicName {
			t.Fatalf("unexpected normalized post: %s", first)
		}
		reordered := fmt.Sprintf(`{"publishLocation":%s,"topic":" #Local   Walk %s ","content":"  fixture caption  "}`, location, name)
		if id := getID(create(srv.create, "/api/posts", key, reordered, "", http.StatusCreated)); id != getID(first) {
			t.Fatalf("reordered JSON replay returned a different post: %d", id)
		}
		trimmed := strings.Replace(body, "  fixture caption  ", "fixture caption", 1)
		create(srv.create, "/api/posts", key, trimmed, "", http.StatusConflict)

		emptyTopics := create(srv.create, "/api/posts", "",
			`{"content":"topic omitted","visibility":"private","topic":"Ignored","topics":[]}`, "", http.StatusCreated)
		var private post
		if err := json.Unmarshal(emptyTopics, &private); err != nil {
			t.Fatal(err)
		}
		if private.Visibility != "private" || private.Topic != "" || len(private.Topics) != 0 {
			t.Fatalf("explicit empty topics unexpectedly used legacy topic: %s", emptyTopics)
		}
	})

	t.Run("destination validation preserves error order", func(t *testing.T) {
		for _, tc := range []struct{ body, want string }{
			{`{"content":"valid","topics":["walk"],"communityId":0,"visibility":"bogus"}`, "invalid topics: maximum 5 topics, 80 characters each"},
			{`{"content":"valid","topic":"walk","visibility":"private","background":"bogus"}`, "invalid post visibility or background"},
			{`{"content":"valid","topic":"walk","visibility":"private"}`, "topic posts must be public"},
			{`{"content":"valid","communityId":0}`, "invalid community id"},
		} {
			response := create(srv.create, "/api/posts", "", tc.body, "", http.StatusBadRequest)
			var problem struct {
				Error string `json:"error"`
			}
			if err := json.Unmarshal(response, &problem); err != nil || problem.Error != tc.want {
				t.Fatalf("destination validation = %s (%v), want %q for %s", response, err, tc.want, tc.body)
			}
		}
	})

	t.Run("failed travel link rolls back post and receipt", func(t *testing.T) {
		const key = "travel_rollback_0123456789abcdef"
		const content = "recap rollback fixture"
		create(srv.create, "/api/posts", key,
			`{"content":"recap rollback fixture","visibility":"private","travelTripId":"10000000-0000-4000-8000-000000000001"}`,
			"", http.StatusNotFound)
		var posts, receipts int
		if err := db.QueryRow(ctx, `SELECT
			(SELECT COUNT(*) FROM posts WHERE user_id=$1 AND content=$2),
			(SELECT COUNT(*) FROM feed_create_receipts WHERE user_id=$1 AND operation='post' AND idempotency_key=$3)`,
			userID, content, key).Scan(&posts, &receipts); err != nil || posts != 0 || receipts != 0 {
			t.Fatalf("rollback left state: posts=%d receipts=%d err=%v", posts, receipts, err)
		}
		retry := `{"content":"recap rollback fixture","visibility":"private"}`
		id := getID(create(srv.create, "/api/posts", key, retry, "", http.StatusCreated))
		var receiptID int64
		if err := db.QueryRow(ctx, "SELECT resource_id FROM feed_create_receipts WHERE user_id=$1 AND operation='post' AND idempotency_key=$2",
			userID, key).Scan(&receiptID); err != nil || receiptID != id {
			t.Fatalf("committed retry receipt: resource_id=%d want=%d err=%v", receiptID, id, err)
		}
		assertCount("posts", "id", id, 1)
	})

	t.Run("concurrent HTTP post retries create one resource", func(t *testing.T) {
		const key = concurrentHTTPPostKey
		raceCtx, stop := context.WithTimeout(ctx, 10*time.Second)
		defer stop()
		const payload = `{"content":"concurrent idempotent POST","visibility":"private"}`
		type result struct {
			code int
			id   int64
			body string
		}
		const callers = 8
		results := make(chan result, callers)
		start := make(chan struct{})
		var wg sync.WaitGroup
		for i := 0; i < callers; i++ {
			wg.Add(1)
			go func() {
				defer wg.Done()
				<-start
				req := httptest.NewRequest(http.MethodPost, "/api/posts", strings.NewReader(payload)).WithContext(raceCtx)
				req.Header.Set("Authorization", "Bearer "+token)
				req.Header.Set("Idempotency-Key", key)
				res := httptest.NewRecorder()
				authx.Middleware("test", http.HandlerFunc(srv.create)).ServeHTTP(res, req)
				var created struct {
					ID int64 `json:"id"`
				}
				_ = json.Unmarshal(res.Body.Bytes(), &created)
				results <- result{code: res.Code, id: created.ID, body: res.Body.String()}
			}()
		}
		close(start)
		wg.Wait()
		close(results)
		var firstID int64
		for got := range results {
			if got.code != http.StatusCreated || got.id <= 0 {
				t.Fatalf("concurrent create response: %d %s", got.code, got.body)
			}
			if firstID == 0 {
				firstID = got.id
			} else if firstID != got.id {
				t.Fatalf("concurrent duplicate Post IDs: %d vs %d", firstID, got.id)
			}
		}
		var count int
		if err := db.QueryRow(ctx, "SELECT COUNT(*) FROM posts WHERE user_id=$1 AND content='concurrent idempotent POST'", userID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 1 {
			t.Fatalf("expected exactly one Post, found %d", count)
		}
		if tracer.inserted.Load() != 1 || tracer.conflicted.Load() < 1 || tracer.started.Load() != tracer.inserted.Load()+tracer.conflicted.Load() {
			t.Fatalf("receipt contention not exercised: start=%d insert=%d conflict=%d", tracer.started.Load(), tracer.inserted.Load(), tracer.conflicted.Load())
		}
		var receipts int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND operation='post' AND idempotency_key=$2 AND resource_id=$3", userID, key, firstID).Scan(&receipts); err != nil || receipts != 1 {
			t.Fatal("concurrent post receipt mismatch", err)
		}
		t.Logf("receipt INSERT outcomes: inserted=%d conflict=%d", tracer.inserted.Load(), tracer.conflicted.Load())
	})

	t.Run("story same key returns original story without duplicate", func(t *testing.T) {
		const key = "create_story_0123456789abcdef"
		body := `{"text":"Idempotent story","background":"berry"}`
		first := getID(create(srv.createStory, "/api/stories", key, body, "", http.StatusCreated))
		second := getID(create(srv.createStory, "/api/stories", key, body, "", http.StatusCreated))
		if first != second {
			t.Fatalf("Story duplicated: %d != %d", first, second)
		}
		assertCount("stories", "id", first, 1)
		create(srv.createStory, "/api/stories", key, `{"text":"different story","background":"berry"}`, "", http.StatusConflict)
		if _, err := db.Exec(ctx, "DELETE FROM stories WHERE id=$1", first); err != nil {
			t.Fatal(err)
		}
		create(srv.createStory, "/api/stories", key, body, "", http.StatusGone)
	})

	t.Run("comment retry creates one row and no duplicate notification", func(t *testing.T) {
		var parentPostID int64
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'comment idempotency parent','public') RETURNING id", userID).Scan(&parentPostID); err != nil {
			t.Fatal(err)
		}
		commenterName := fmt.Sprintf("feed_idempotency_commenter_%d", time.Now().UnixNano())
		var commenterID int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'test',$2) RETURNING id`, commenterName+"@example.invalid", commenterName).Scan(&commenterID); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", commenterID)
		commenterToken, err := authx.Sign("test", commenterID, commenterName, commenterName)
		if err != nil {
			t.Fatal(err)
		}
		path := fmt.Sprintf("/api/posts/%d/comments", parentPostID)
		const key = "create_comment_0123456789abcdef"
		sendComment := func(body string, want int) {
			t.Helper()
			req := httptest.NewRequest(http.MethodPost, path, strings.NewReader(body))
			req.Header.Set("Authorization", "Bearer "+commenterToken)
			req.Header.Set("Idempotency-Key", key)
			req.SetPathValue("id", fmt.Sprint(parentPostID))
			res := httptest.NewRecorder()
			authx.Middleware("test", http.HandlerFunc(srv.addComment)).ServeHTTP(res, req)
			if res.Code != want {
				t.Fatalf("comment status=%d want=%d body=%s", res.Code, want, res.Body.String())
			}
		}
		body := `{"content":"Idempotent comment"}`
		sendComment(body, http.StatusCreated)
		sendComment(body, http.StatusCreated)
		var count int
		if err := db.QueryRow(ctx, "SELECT COUNT(*) FROM comments WHERE post_id=$1 AND content='Idempotent comment'", parentPostID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 1 {
			t.Fatalf("comment created %d times", count)
		}
		sendComment(`{"content":"Modified comment"}`, http.StatusConflict)
		if err := db.QueryRow(ctx, "SELECT COUNT(*) FROM comments WHERE post_id=$1", parentPostID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 1 {
			t.Fatalf("comment count changed after key mismatch: %d", count)
		}
		if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM activity_notifications
			WHERE post_id=$1 AND user_id=$2 AND actor_id=$3 AND kind='comment'`,
			parentPostID, userID, commenterID).Scan(&count); err != nil {
			t.Fatal(err)
		}
		if count != 1 {
			t.Fatalf("expected one notification despite replay, got %d", count)
		}
		if _, err := db.Exec(ctx, "DELETE FROM comments WHERE post_id=$1 AND user_id=$2", parentPostID, commenterID); err != nil {
			t.Fatal(err)
		}
		sendComment(body, http.StatusGone)
	})
}
