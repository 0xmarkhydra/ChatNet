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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestExpiringMessageTranslationIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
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
	name := fmt.Sprintf("translate_ttl_%d", time.Now().UnixNano())
	var user, room, id int64
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&user); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", user)
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:translate:text:%d:%d", bucket, user))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("translation expiry fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("translation expiry fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("translation expiry fixture keys remain", err)
		}
	}()
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", user).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", room, user)
	if err = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text,expires_at) VALUES($1,$2,$3,NOW()+INTERVAL '1 hour') RETURNING id", room, user, name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','thread fixture','fixture','fixture')", id)
	var providerCalls int
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		providerCalls++
		if _, e := db.Exec(ctx, "UPDATE messages SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", id); e != nil {
			t.Error(e)
			w.WriteHeader(500)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"output_text":"fake translated"}`))
	}))
	defer provider.Close()
	s := &server{db: db, redis: rdb, ai: openAIProvider{apiKey: "fixture", baseURL: provider.URL, model: "fixture", apiStyle: "responses", provider: "fixture", client: provider.Client(), authHeader: "Authorization", authScheme: "Bearer"}}
	token, err := authx.Sign("translate-ttl", user, name, name)
	if err != nil {
		t.Fatal(err)
	}
	call := func(status int) map[string]any {
		t.Helper()
		r := httptest.NewRequest("POST", "/api/translate", strings.NewReader(fmt.Sprintf(`{"messageId":%d,"target":"en"}`, id))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware("translate-ttl", http.HandlerFunc(s.translate)).ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%d want %d %s", w.Code, status, w.Body.String())
		}
		var result map[string]any
		if err = json.Unmarshal(w.Body.Bytes(), &result); err != nil {
			t.Fatal(err)
		}
		return result
	}
	if got := call(200); got["translatedText"] != "thread fixture" {
		t.Fatal(got)
	}
	exec("UPDATE messages SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", id)
	call(404)
	if providerCalls != 0 {
		t.Fatal("expired message reached provider")
	}
	exec("DELETE FROM message_translations WHERE message_id=$1", id)
	exec("UPDATE messages SET expires_at=NOW()+INTERVAL '1 hour' WHERE id=$1", id)
	call(404)
	if providerCalls != 1 {
		t.Fatal("mock was not called once")
	}
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM message_translations WHERE message_id=$1", id).Scan(&count); err != nil || count != 0 {
		t.Fatal("expired translation written", count, err)
	}
	if exists, e := rdb.Exists(ctx, s.ai.info().cacheKey(name, "en")).Result(); e != nil || exists != 0 {
		t.Fatal("expiring text cached globally", exists, e)
	}
}
