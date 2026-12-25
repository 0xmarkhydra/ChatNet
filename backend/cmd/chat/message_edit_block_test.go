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
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// INC-P0-03: a block stops new words in a direct chat, edits of old messages
// included, in both directions. Recalling one's own message still works.
func TestDirectBlockStopsEditsButKeepsRecallIntegration(t *testing.T) {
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
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var ids [2]int64
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("editblk_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		if tokens[i], err = authx.Sign("edit-block-test", ids[i], name, name); err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", directKey(ids[0], ids[1]), ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member'),($1,$3,'member')", room, ids[0], ids[1])
	post := func(author int) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'old words') RETURNING id", room, ids[author]).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	mux.Handle("PATCH /api/messages/{id}", authx.Middleware("edit-block-test", http.HandlerFunc(s.editMessage)))
	mux.Handle("DELETE /api/messages/{id}", authx.Middleware("edit-block-test", http.HandlerFunc(s.deleteMessage)))
	call := func(actor int, method string, msg int64, want int) {
		t.Helper()
		r := httptest.NewRequest(method, fmt.Sprintf("/api/messages/%d", msg), strings.NewReader(`{"text":"new words"}`)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("user %d %s message %d: %d want %d: %s", actor, method, msg, w.Code, want, w.Body.String())
		}
	}
	fromA, fromB := post(0), post(1)
	call(0, "PATCH", fromA, http.StatusOK)
	for _, block := range [][2]int{{0, 1}, {1, 0}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[block[0]], ids[block[1]])
		call(0, "PATCH", fromA, http.StatusForbidden)
		call(1, "PATCH", fromB, http.StatusForbidden)
		call(block[1], "DELETE", post(block[1]), http.StatusOK)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1", ids[block[0]])
	}
	call(1, "PATCH", fromB, http.StatusOK)
	var text string
	if err = db.QueryRow(ctx, "SELECT text FROM messages WHERE id=$1", fromA).Scan(&text); err != nil || text != "new words" {
		t.Fatalf("edit before the block was lost: %q %v", text, err)
	}
}
