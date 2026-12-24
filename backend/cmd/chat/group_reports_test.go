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

func TestGroupReportsIntegration(t *testing.T) {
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
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "group-report-fixture"
	var ids [3]int64
	var tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("gr_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign(secret, ids[i], name, name)
		if e != nil {
			t.Fatal(e)
		}
	}
	rooms := []int64{}
	defer func() {
		for _, room := range rooms {
			_, _ = db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
		}
	}()
	newRoom := func(kind, visibility string) int64 {
		t.Helper()
		var id int64
		if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_description,group_visibility,group_avatar_ref) VALUES($1,'Original name',$2,'Original description',$3,'fixture-avatar') RETURNING id", kind, ids[0], visibility).Scan(&id); e != nil {
			t.Fatal(e)
		}
		rooms = append(rooms, id)
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", id, ids[0], ids[1])
		return id
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	mux.Handle("POST /api/conversations/{id}/report", authx.Middleware(secret, http.HandlerFunc(s.reportGroup)))
	raw := func(actor int, room int64, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", fmt.Sprintf("/api/conversations/%d/report", room), strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	req := func(actor int, room int64, body string, status int) {
		t.Helper()
		w := raw(actor, room, body)
		if w.Code != status {
			t.Fatalf("actor %d room %d got %d want %d: %s", actor, room, w.Code, status, w.Body.String())
		}
	}
	private := newRoom("group", "private")
	const report = `{"reason":"Abuse","details":"Fixture details"}`
	req(2, private, report, 404)
	req(1, newRoom("direct", "private"), report, 400)
	req(1, private, `{"reason":"","details":"x"}`, 400)
	replies := make(chan int, 2)
	for i := 0; i < 2; i++ {
		go func() { replies <- raw(1, private, report).Code }()
	}
	a, b := <-replies, <-replies
	if !(a == 201 && b == 200 || a == 200 && b == 201) {
		t.Fatalf("concurrent duplicates %d,%d", a, b)
	}
	exec("UPDATE conversations SET name='Changed name',group_description='Changed description',group_avatar_ref='changed-avatar' WHERE id=$1", private)
	req(1, private, `{"reason":"Changed report","details":"different"}`, 200)
	var name, description, avatar, reason, details string
	if e = db.QueryRow(ctx, `SELECT group_snapshot->>'name',group_snapshot->>'description',group_snapshot->>'avatarRef',reason,group_report_details
 FROM feed_reports WHERE reporter_id=$1 AND target_type='community' AND target_id=$2`, ids[1], private).Scan(&name, &description, &avatar, &reason, &details); e != nil || name != "Original name" || description != "Original description" || avatar != "fixture-avatar" || reason != "Abuse" || details != "Fixture details" {
		t.Fatal("snapshot changed", name, description, avatar, reason, details, e)
	}
	var count int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1", private).Scan(&count); e != nil || count != 0 {
		t.Fatal("group report visible in audit", count, e)
	}
	public := newRoom("group", "public")
	req(2, public, report, 201)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2])
	req(2, public, report, 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[2])
	for i := 0; i < 9; i++ {
		req(1, newRoom("group", "private"), report, 201)
	}
	req(1, newRoom("group", "private"), report, 429)
	req(1, private, report, 200)
}
