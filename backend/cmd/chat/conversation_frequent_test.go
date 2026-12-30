package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestFrequentConversationsIntegration(t *testing.T) {
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid disposable database configuration")
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	// Keep the pool open until all fixture cleanup callbacks have run.
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err = database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	addUser := func(label string) int64 {
		t.Helper()
		var id int64
		name := fmt.Sprintf("frequent_%s_%d", label, time.Now().UnixNano())
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
			defer stop()
			if tag, err := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", id); err != nil || tag.RowsAffected() != 1 {
				t.Error("frequent conversation user cleanup failed", err)
			}
		})
		return id
	}
	me := addUser("me")
	// mine and theirs are message counts; age moves all of them into the past.
	addRoom := func(label string, mine, theirs int, age string) (room, other int64) {
		t.Helper()
		other = addUser(label)
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,created_by) VALUES('direct',$1) RETURNING id`, me).Scan(&room); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
			defer stop()
			if tag, err := db.Exec(cleanup, "DELETE FROM conversations WHERE id=$1", room); err != nil || tag.RowsAffected() != 1 {
				t.Error("frequent conversation room cleanup failed", err)
			}
		})
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", room, me, other)
		for sender, count := range map[int64]int{me: mine, other: theirs} {
			exec(`INSERT INTO messages(conversation_id,user_id,text,created_at)
				SELECT $1,$2,'x',NOW()-$4::interval FROM generate_series(1,$3::int)`, room, sender, count, age)
		}
		return room, other
	}
	old, _ := addRoom("old", 9, 0, "90 days")
	few, _ := addRoom("few", 1, 20, "1 hour")
	most, _ := addRoom("most", 5, 1, "1 day")
	addRoom("stranger", 0, 7, "1 minute")
	locked, _ := addRoom("locked", 6, 0, "1 minute")
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", locked, me)
	_, blocker := addRoom("blocker", 7, 0, "1 minute")
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", blocker, me)

	secret := "conversation-frequent-synthetic"
	token, err := authx.Sign(secret, me, "frequent", "frequent", "aa000000-0000-4000-8000-000000000087")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	handler := authx.Middleware(secret, http.HandlerFunc(s.listConversations))
	get := func(query string, status int) []int64 {
		t.Helper()
		req := httptest.NewRequest("GET", "/api/conversations"+query, nil)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s: %d want %d: %s", query, w.Code, status, w.Body.String())
		}
		if status != http.StatusOK {
			return nil
		}
		var items []conversation
		if err := json.Unmarshal(w.Body.Bytes(), &items); err != nil {
			t.Fatal(err)
		}
		ids := []int64{}
		for _, item := range items {
			ids = append(ids, item.ID)
		}
		return ids
	}
	if got, want := get("?type=direct&sort=frequent&limit=12", 200), []int64{most, few, old}; !slices.Equal(got, want) {
		t.Fatalf("frequent order %v want %v", got, want)
	}
	if got := get("?type=direct&sort=frequent&limit=1", 200); !slices.Equal(got, []int64{most}) {
		t.Fatalf("limit ignored: %v", got)
	}
	if got := get("?type=direct", 200); len(got) != 5 {
		t.Fatalf("the normal list changed: %v", got)
	}
	get("?sort=oldest", 400)
}
