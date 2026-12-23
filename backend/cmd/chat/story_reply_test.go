package main

import (
	"chatnet/internal/database"
	"context"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"net/http/httptest"
	"os"
	"testing"
	"time"
)

func TestStoryReplyFingerprint(t *testing.T) {
	one, two := int64(29), int64(30)
	legacy := messageRequestFingerprintForwarded(12, "reply", nil, nil, false, 0)
	without := messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, nil)
	first := messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, &one)
	second := messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, &two)
	if legacy != without || first == legacy || first == second || first != messageRequestFingerprintStory(12, "reply", nil, nil, false, 0, &one) {
		t.Fatal("story reference must be immutable and preserve ordinary message fingerprints")
	}
}

func TestStoryReplyHiddenViewerIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	var ids [2]int64
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("story_reply_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	var conv, story int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,created_by,direct_key) VALUES('direct',$1,$2) RETURNING id", ids[0], fmt.Sprintf("%d:%d", ids[0], ids[1])).Scan(&conv); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", conv)
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", conv, ids[0], ids[1])
	if e = db.QueryRow(ctx, "INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text','fixture','berry') RETURNING id", ids[0]).Scan(&story); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM stories WHERE id=$1", story)
	s := &server{db: db}
	check := func(ok bool) {
		t.Helper()
		tx, e := db.Begin(ctx)
		if e != nil {
			t.Fatal(e)
		}
		defer tx.Rollback(ctx)
		w := httptest.NewRecorder()
		r := httptest.NewRequest("POST", "/fixture", nil).WithContext(ctx)
		if got := s.validateStoryReply(w, r, tx, conv, ids[1], story); got != ok || (!ok && w.Code != 404) {
			t.Fatalf("allowed=%v want=%v status=%d: %s", got, ok, w.Code, w.Body.String())
		}
	}
	check(true)
	exec("INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", ids[0], ids[1])
	check(false)
	exec("DELETE FROM story_hidden_viewers WHERE owner_id=$1", ids[0])
	check(true)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	check(false)
}
