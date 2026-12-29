package main

import (
	"context"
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

func TestPrivateChannelTranslationIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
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
	var ids [3]int64
	var tokens [3]string
	for i := range ids {
		name := fmt.Sprintf("pct_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign("pct", ids[i], name, name)
		if e != nil {
			t.Fatal(e)
		}
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			for _, uid := range ids {
				owned = append(owned, fmt.Sprintf("chatnet:rate:translate:text:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("private translation fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("private translation fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("private translation fixture keys remain", err)
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var room, channel, msg int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", ids[0]).Scan(&room); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "member", "admin"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	if e = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'private',$2,true) RETURNING id", room, ids[0]).Scan(&channel); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", channel, room, ids[1])
	text := fmt.Sprintf("private fixture %d", room)
	if e = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,channel_id,user_id,text) VALUES($1,$2,$3,$4) RETURNING id", room, channel, ids[0], text).Scan(&msg); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','cached private fixture','fixture','fixture')", msg)
	calls := 0
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		calls++
		if _, err := db.Exec(ctx, "DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", channel, ids[1]); err != nil {
			t.Error(err)
			w.WriteHeader(500)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"output_text":"fixture"}`))
	}))
	defer provider.Close()
	s := &server{db: db, redis: rdb, ai: openAIProvider{apiKey: "fixture", baseURL: provider.URL, model: "fixture", apiStyle: "responses", provider: "fixture", client: provider.Client(), authHeader: "Authorization", authScheme: "Bearer"}}
	req := func(actor int, status int) string {
		t.Helper()
		r := httptest.NewRequest("POST", "/api/translate", strings.NewReader(fmt.Sprintf(`{"messageId":%d,"target":"en"}`, msg))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		authx.Middleware("pct", http.HandlerFunc(s.translate)).ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("actor %d got %d want %d %s", actor, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	req(2, 404)
	if got := req(1, 200); !strings.Contains(got, "cached private fixture") {
		t.Fatal(got)
	}
	// The owner locks the chat: only a session that entered the PIN reads it.
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", room, ids[0])
	sid := fmt.Sprintf("translate-lock-%d", room)
	if tokens[0], e = authx.Sign("pct", ids[0], "fixture", "fixture", sid); e != nil {
		t.Fatal(e)
	}
	req(0, 404)
	unlockKey := authx.ChatLockKey(ids[0], authx.ChatLockSession(sid))
	if e = rdb.Set(ctx, unlockKey, "1", time.Minute).Err(); e != nil {
		t.Fatal(e)
	}
	defer rdb.Del(context.Background(), unlockKey)
	if got := req(0, 200); !strings.Contains(got, "cached private fixture") {
		t.Fatal(got)
	}
	exec("DELETE FROM message_translations WHERE message_id=$1", msg)
	req(1, 404)
	req(1, 404)
	if calls != 1 {
		t.Fatal("unexpected provider calls", calls)
	}
	var count int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM message_translations WHERE message_id=$1", msg).Scan(&count); e != nil || count != 0 {
		t.Fatal("revoked translation persisted", count, e)
	}
	if exists, e := rdb.Exists(ctx, s.ai.info().cacheKey(text, "en")).Result(); e != nil || exists != 0 {
		t.Fatal("private translation cached globally", exists, e)
	}
}
