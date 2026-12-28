package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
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

func TestTranslationHistoryIntegration(t *testing.T) {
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
	for i := 0; i < 2; i++ {
		if e = database.Migrate(ctx, db); e != nil {
			t.Fatal(e)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	var ids [2]int64
	var tokens [2]string
	firstBucket := time.Now().Unix() / 60
	var redisKeys []string
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		for _, id := range ids {
			if id == 0 {
				continue
			}
			for bucket := firstBucket; bucket <= time.Now().Unix()/60; bucket++ {
				redisKeys = append(redisKeys, fmt.Sprintf("chatnet:rate:translate:text:%d:%d", bucket, id))
			}
		}
		if len(redisKeys) > 0 {
			if err := rdb.Del(cleanup, redisKeys...).Err(); err != nil {
				t.Errorf("clean translation history fixture keys: %v", err)
			}
		}
	}()
	const secret = "translation-history-fixture"
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("th_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		redisKeys = append(redisKeys, fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid))
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	calls := 0
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		var payload struct {
			Input string `json:"input"`
		}
		if json.NewDecoder(r.Body).Decode(&payload) != nil {
			w.WriteHeader(400)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		json.NewEncoder(w).Encode(map[string]string{"output_text": "translated " + payload.Input})
	}))
	defer provider.Close()
	s := &server{db: db, redis: rdb, ai: openAIProvider{apiKey: "fixture", baseURL: provider.URL, model: "fixture", apiStyle: "responses", provider: "history-fixture", client: provider.Client(), authHeader: "Authorization", authScheme: "Bearer"}, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTranslationHistory(mux)
	mux.Handle("POST /api/translate", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.translate)))
	req := func(actor int, method, path string, payload any, status int) string {
		t.Helper()
		var body []byte
		if payload != nil {
			body, _ = json.Marshal(payload)
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: status %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		if strings.HasPrefix(path, "/api/translate/history") && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("history can be cached")
		}
		return w.Body.String()
	}
	const path = "/api/translate/history"
	type page struct {
		Items      []historyEntry
		NextCursor *string
	}
	list := func(actor int, query string, want int) page {
		t.Helper()
		raw := req(actor, "GET", path+query, nil, 200)
		var v page
		if json.Unmarshal([]byte(raw), &v) != nil || len(v.Items) != want {
			t.Fatal(raw, want)
		}
		return v
	}
	translate := func(actor int, id uuid.UUID, text string, status int) string {
		t.Helper()
		return req(actor, "POST", "/api/translate", map[string]any{"historyId": id.String(), "text": text, "target": "en"}, status)
	}
	a, b, c, d := uuid.New(), uuid.New(), uuid.New(), uuid.New()
	if raw := req(0, "GET", path+"/settings", nil, 200); !strings.Contains(raw, `"enabled":true`) {
		t.Fatal(raw)
	}
	translate(0, a, "fixture alpha", 200)
	before := calls
	raw := translate(0, a, "fixture alpha", 200)
	if calls != before || !strings.Contains(raw, `"cache":"history"`) {
		t.Fatal(raw, calls, before)
	}
	translate(0, a, "different text", 409)
	list(0, "", 1)
	// Explicit manual history keeps neither input nor provider result in the shared translation cache.
	if n, e := rdb.Exists(ctx, s.ai.info().cacheKey("fixture alpha", "en")).Result(); e != nil || n != 0 {
		t.Fatal("history shared cache entry", n, e)
	}
	translate(0, b, "fixture beta", 200)
	translate(0, c, "fixture gamma", 200)
	v := list(0, "?limit=2", 2)
	if v.NextCursor == nil {
		t.Fatal("missing cursor")
	}
	tail := list(0, "?limit=2&cursor="+url.QueryEscape(*v.NextCursor), 1)
	if tail.NextCursor != nil {
		t.Fatal("unexpected extra cursor")
	}
	list(0, "?q=beta", 1)
	list(0, "?q=%25", 0)
	list(1, "", 0)
	req(1, "PATCH", path+"/"+a.String()+"/favorite", map[string]bool{"favorite": true}, 404)
	req(1, "DELETE", path+"/"+a.String(), nil, 404)
	req(0, "PATCH", path+"/"+a.String()+"/favorite", map[string]bool{"favorite": true}, 200)
	exec("UPDATE translation_history SET created_at=NOW()-INTERVAL '91 days' WHERE user_id=$1 AND id IN ($2,$3)", ids[0], a, b)
	list(0, "", 2)
	v = list(0, "?favorites=true", 1)
	if v.Items[0].ID != a {
		t.Fatal("favorite missing")
	}
	if e = s.purgeTranslationHistory(ctx); e != nil {
		t.Fatal(e)
	}
	var n int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM translation_history WHERE user_id=$1 AND id=$2", ids[0], b).Scan(&n); e != nil || n != 0 {
		t.Fatal(n, e)
	}
	req(0, "PUT", path+"/settings", map[string]bool{"enabled": false}, 200)
	translate(0, d, "disabled fixture", 200)
	list(0, "", 2)
	if e = db.QueryRow(ctx, "SELECT count(*) FROM translation_history WHERE user_id=$1 AND id=$2", ids[0], d).Scan(&n); e != nil || n != 0 {
		t.Fatal("disabled history write", n, e)
	}
	legacyText := "legacy input " + uuid.NewString()
	legacyKey := s.ai.info().cacheKey(legacyText, "en")
	redisKeys = append(redisKeys, legacyKey)
	legacyBody := map[string]any{"text": legacyText, "target": "en"}
	if raw := req(0, "POST", "/api/translate", legacyBody, 200); !strings.Contains(raw, `"cache":"miss"`) {
		t.Fatal("legacy translation did not populate its own cache", raw)
	}
	before = calls
	if raw := req(0, "POST", "/api/translate", legacyBody, 200); !strings.Contains(raw, `"cache":"hit"`) || calls != before {
		t.Fatal("legacy translation cache not reused", raw)
	}
	req(0, "POST", "/api/translate", map[string]any{"historyId": uuid.NewString(), "text": "chat automatic", "target": "en", "automatic": true, "messageId": 1}, 400)
	req(0, "POST", "/api/translate", map[string]any{"historyId": uuid.NewString(), "text": "chat manual", "target": "en", "messageId": 1}, 400)
	list(0, "", 2)
	translate(1, a, "other account", 200)
	list(1, "", 1) // app IDs scoped to user
	req(0, "DELETE", path+"/"+c.String(), nil, 204)
	list(0, "", 1)
	req(0, "DELETE", path, nil, 204)
	list(0, "", 0)
	list(1, "", 1)
	req(0, "GET", path+"?cursor=invalid", nil, 400)
	req(0, "GET", path+"?limit=0", nil, 400)
	req(0, "PUT", path+"/settings", map[string]bool{"enabled": true}, 200)
	translate(0, d, "enabled fixture", 200)
	list(0, "", 1)
}
