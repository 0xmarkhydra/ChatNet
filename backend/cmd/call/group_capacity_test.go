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
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGroupCallCapacityIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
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
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	ids := make([]int64, maxCallParticipants+2)
	tokens := make([]string, len(ids))
	prefix := fmt.Sprintf("capacity_%d", time.Now().UnixNano())
	for i := range ids {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("capacity-fixture", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var groupID int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','capacity fixture',$1) RETURNING id", ids[0]).Scan(&groupID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", groupID)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,uid,CASE WHEN uid=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) uid", groupID, ids[0], ids)
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, liveKitURL: "wss://rtc.example.test", liveKitAPIKey: "fixture", liveKitAPISecret: "0123456789abcdef0123456789abcdef"}
	mux := http.NewServeMux()
	mux.Handle("POST /api/calls", authx.Middleware("capacity-fixture", http.HandlerFunc(s.createCall)))
	mux.Handle("POST /api/calls/{id}/join", authx.Middleware("capacity-fixture", http.HandlerFunc(s.joinCall)))
	call := func(actor int, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	want := func(actor int, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		w := call(actor, path, body)
		if w.Code != status {
			t.Fatalf("actor %d status %d want %d: %s", actor, w.Code, status, w.Body.String())
		}
		return w
	}
	w := want(0, "/api/calls", fmt.Sprintf(`{"conversationId":%d,"mediaType":"audio"}`, groupID), 201)
	var c callSession
	if err = json.Unmarshal(w.Body.Bytes(), &c); err != nil || c.ID == "" {
		t.Fatalf("bad call response: %v", err)
	}
	defer db.Exec(context.Background(), "DELETE FROM call_sessions WHERE id=$1", c.ID)
	var count int
	if err = db.QueryRow(ctx, "SELECT COUNT(*) FROM call_participants WHERE call_id=$1", c.ID).Scan(&count); err != nil || count != len(ids) {
		t.Fatalf("large group invites %d want %d: %v", count, len(ids), err)
	}
	path := "/api/calls/" + c.ID + "/join"
	for i := 1; i < maxCallParticipants-1; i++ {
		want(i, path, "", 200)
	}
	type result struct{ actor, status int }
	results := make(chan result, 2)
	start := make(chan struct{})
	for _, i := range []int{maxCallParticipants - 1, maxCallParticipants} {
		go func(actor int) { <-start; results <- result{actor, call(actor, path, "").Code} }(i)
	}
	close(start)
	first, second := <-results, <-results
	if first.status == 409 {
		first, second = second, first
	}
	if first.status != 200 || second.status != 409 {
		t.Fatalf("last slot: %+v %+v", first, second)
	}
	assertCount := func(expected int) {
		t.Helper()
		var n int
		if e := db.QueryRow(ctx, "SELECT COUNT(*) FROM call_participants WHERE call_id=$1 AND joined_at IS NOT NULL AND left_at IS NULL AND declined_at IS NULL", c.ID).Scan(&n); e != nil || n != expected {
			t.Fatalf("joined %d want %d: %v", n, expected, e)
		}
	}
	assertCount(maxCallParticipants)
	want(0, path, "", 200)
	assertCount(maxCallParticipants)
	want(maxCallParticipants+1, path, "", 409)
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", groupID, ids[first.actor])
	// Use the existing durable removal job. No real LiveKit endpoint is contacted.
	job := callRevocation{Reason: "member_removed", ConversationID: groupID, ActorUserID: ids[0], TargetUserID: ids[first.actor]}
	if err = db.QueryRow(ctx, "INSERT INTO call_revocations(reason,conversation_id,actor_user_id,target_user_id) VALUES('member_removed',$1,$2,$3) RETURNING id,created_at", groupID, ids[0], ids[first.actor]).Scan(&job.ID, &job.CreatedAt); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM call_revocations WHERE id=$1", job.ID)
	revoker := &server{db: db, redis: rdb}
	if _, err = revoker.processCallRevocation(ctx, job); err != nil {
		t.Fatal(err)
	}
	assertCount(maxCallParticipants - 1)
	want(first.actor, path, "", 404)
	want(second.actor, path, "", 200)
	assertCount(maxCallParticipants)
}
