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
	"github.com/redis/go-redis/v9"
)

func TestTranslateCharacterizationHTTP(t *testing.T) {
	const valid = "{\"text\":\"hello\",\"target\":\"vi\"}"
	const secret = "translate-characterization-fixture"
	token, err := authx.Sign(secret, 1, "fixture", "Fixture")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name      string
		body      string
		anonymous bool
		configure func(*server)
		upstream  int
		want      int
		calls     int32
	}{
		{name: "unauthenticated", body: valid, anonymous: true, want: 401},
		{name: "malformed JSON", body: "{", want: 400},
		{name: "target required", body: "{\"text\":\"hello\"}", want: 400},
		{name: "target invalid", body: "{\"text\":\"hello\",\"target\":\"not-a-language\"}", want: 400},
		{name: "blank text", body: "{\"text\":\"  \",\"target\":\"vi\"}", want: 400},
		{name: "oversize", body: "{\"text\":\"" + strings.Repeat("a", 8001) + "\",\"target\":\"vi\"}", want: 400},
		{name: "missing configuration", body: valid, configure: func(s *server) { s.ai.apiKey = "" }, want: 503},
		{name: "provider failure", body: valid, upstream: 502, want: 502, calls: 1},
		{name: "success", body: "{\"text\":\" hello \",\"target\":\" VI \"}", want: 200, calls: 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var calls atomic.Int32
			upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				calls.Add(1)
				if tc.upstream != 0 {
					http.Error(w, "fixture provider failure", tc.upstream)
					return
				}
				w.Header().Set("Content-Type", "application/json")
				_, _ = w.Write([]byte("{\"output_text\":\"Xin chao\"}"))
			}))
			defer upstream.Close()
			s := &server{
				ai: openAIProvider{
					apiKey: "fixture-key", baseURL: upstream.URL, model: "fixture-model",
					apiStyle: "responses", provider: "fixture", authHeader: "Authorization",
					authScheme: "Bearer", client: upstream.Client(),
				},
			}
			if tc.configure != nil {
				tc.configure(s)
			}
			req := httptest.NewRequest(http.MethodPost, "/api/translate", strings.NewReader(tc.body))
			if !tc.anonymous {
				req.Header.Set("Authorization", "Bearer "+token)
			}
			res := httptest.NewRecorder()
			authx.Middleware(secret, http.HandlerFunc(s.translate)).ServeHTTP(res, req)
			if res.Code != tc.want {
				t.Fatalf("status=%d want=%d body=%s", res.Code, tc.want, res.Body.String())
			}
			if tc.want == http.StatusOK {
				var body map[string]string
				if err := json.Unmarshal(res.Body.Bytes(), &body); err != nil {
					t.Fatal(err)
				}
				if body["translatedText"] != "Xin chao" || body["provider"] != "fixture" || body["model"] != "fixture-model" || body["cache"] != "miss" || body["apiStyle"] != "responses" {
					t.Fatalf("unexpected response: %v", body)
				}
			}
			if calls.Load() != tc.calls {
				t.Fatalf("provider calls=%d want=%d", calls.Load(), tc.calls)
			}
		})
	}
}

// Uses only the integration databases provided by the disposable CI environment.
func TestTranslateMembershipCacheIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	redisURL := os.Getenv("CHATNET_TEST_REDIS_URL")
	if redisURL == "" && os.Getenv("CHATNET_TEST_REDIS_ADDR") != "" {
		redisURL = "redis://" + os.Getenv("CHATNET_TEST_REDIS_ADDR") + "/0"
	}
	if dsn == "" || redisURL == "" {
		t.Skip("requires disposable PostgreSQL and Redis fixtures")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := database.Open(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	options, err := redis.ParseURL(redisURL)
	if err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(options)
	t.Cleanup(func() { _ = rdb.Close() })
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}

	var users []int64
	var cid, mid int64
	t.Cleanup(func() {
		cleanup, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if cid != 0 {
			if _, err := db.Exec(cleanup, "DELETE FROM conversations WHERE id=$1", cid); err != nil {
				t.Errorf("fixture conversation cleanup: %v", err)
			}
		}
		for _, uid := range users {
			if _, err := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", uid); err != nil {
				t.Errorf("fixture user cleanup: %v", err)
			}
		}
	})
	stamp := time.Now().UnixNano()
	for i := 0; i < 2; i++ {
		name := fmt.Sprintf("st_%d_%d", stamp, i)
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		users = append(users, id)
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			for _, uid := range users {
				owned = append(owned, fmt.Sprintf("chatnet:rate:translate:text:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("translation characterization fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("translation characterization fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("translation characterization fixture keys remain", err)
		}
	}()
	if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Translate fixture',$1) RETURNING id", users[0]).Scan(&cid); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", cid, users[0]); err != nil {
		t.Fatal(err)
	}
	source := fmt.Sprintf("translate fixture %d", stamp)
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3) RETURNING id", cid, users[0], source).Scan(&mid); err != nil {
		t.Fatal(err)
	}

	var calls atomic.Int32
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls.Add(1)
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte("{\"output_text\":\"Xin chao\"}"))
	}))
	defer upstream.Close()
	s := &server{
		db: db, redis: rdb,
		ai: openAIProvider{
			apiKey: "fixture-key", baseURL: upstream.URL, model: "fixture-model",
			apiStyle: "responses", provider: "fixture", authHeader: "Authorization",
			authScheme: "Bearer", client: upstream.Client(),
		},
	}
	key := s.ai.info().cacheKey(source, "vi")
	t.Cleanup(func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		if err := rdb.Del(cleanup, key).Err(); err != nil {
			t.Errorf("fixture cache cleanup: %v", err)
		}
	})
	const secret = "translate-characterization-fixture"
	mux := authx.Middleware(secret, http.HandlerFunc(s.translate))
	request := func(uid int64, body string) *httptest.ResponseRecorder {
		t.Helper()
		token, err := authx.Sign(secret, uid, "fixture", "Fixture")
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(http.MethodPost, "/api/translate", strings.NewReader(body))
		req.RemoteAddr = "192.0.2.246:12345"
		req.Header.Set("Authorization", "Bearer "+token)
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		return res
	}
	check := func(res *httptest.ResponseRecorder, status int, cache string) {
		t.Helper()
		if res.Code != status {
			t.Fatalf("status=%d want=%d body=%s", res.Code, status, res.Body.String())
		}
		if status == http.StatusOK {
			var body map[string]string
			if err := json.Unmarshal(res.Body.Bytes(), &body); err != nil {
				t.Fatal(err)
			}
			if body["cache"] != cache || body["translatedText"] != "Xin chao" {
				t.Fatalf("unexpected response: %v", body)
			}
		}
	}
	message := fmt.Sprintf("{\"messageId\":%d,\"text\":\"ignored\",\"target\":\"vi\"}", mid)
	plain := fmt.Sprintf("{\"text\":%q,\"target\":\"vi\"}", source)
	check(request(users[1], message), 404, "")
	if calls.Load() != 0 {
		t.Fatal("non-member must not call provider")
	}
	check(request(users[0], message), 200, "miss")
	check(request(users[0], message), 200, "thread")
	check(request(users[0], plain), 200, "hit")

	check(request(users[1], message), 404, "")
	if calls.Load() != 1 {
		t.Fatalf("provider calls=%d, want one miss only", calls.Load())
	}
}
