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

func TestConversationAutomaticTranslationIntegration(t *testing.T) {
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
	var user, room, msg int64
	name := fmt.Sprintf("auto_%d", time.Now().UnixNano())
	if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&user); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", user)
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", user).Scan(&room); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", room, user)
	if e = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'fixture') RETURNING id", room, user).Scan(&msg); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','cached fixture','fixture','fixture')", msg)
	var providerCalls int
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		providerCalls++
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"output_text":"fake"}`))
	}))
	defer provider.Close()
	s := &server{db: db, redis: rdb, ai: openAIProvider{apiKey: "fixture", baseURL: provider.URL, model: "fixture", apiStyle: "responses", provider: "fixture", client: provider.Client(), authHeader: "Authorization", authScheme: "Bearer"}}
	token, e := authx.Sign("auto-policy", user, name, name)
	if e != nil {
		t.Fatal(e)
	}
	req := func(body string, status int) string {
		t.Helper()
		r := httptest.NewRequest("POST", "/api/translate", strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware("auto-policy", http.HandlerFunc(s.translate)).ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("got%d want%d %s", w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	body := fmt.Sprintf(`{"messageId":%d,"target":"en","automatic":true}`, msg)
	req(`{"text":"fixture","target":"en","automatic":true}`, 400)
	if got := req(body, 200); !strings.Contains(got, "cached fixture") {
		t.Fatal(got)
	}
	exec("INSERT INTO conversation_translation_preferences(conversation_id,user_id,mode) VALUES($1,$2,'off')", room, user)
	req(body, 409)
	req(fmt.Sprintf(`{"messageId":%d,"target":"en"}`, msg), 200) // legacy/manual
	exec("UPDATE conversation_translation_preferences SET mode='on',target_language='ja' WHERE conversation_id=$1 AND user_id=$2", room, user)
	req(body, 409)
	exec("UPDATE conversation_translation_preferences SET target_language='en' WHERE conversation_id=$1 AND user_id=$2", room, user)
	req(body, 200)
	exec("INSERT INTO e2ee_mls_groups(conversation_id,epoch) VALUES($1,1)", room)
	req(body, 409)
	if providerCalls != 0 {
		t.Fatal("automatic-disabled content reached provider")
	}
}
