package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// A message hidden from a group member's history must not be translatable by
// ID either: blocks hide it in both directions, and so does a cleared history.
func TestTranslationHonoursGroupBlocksIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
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
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var ids [3]int64
	for i := range ids {
		name := fmt.Sprintf("tblk_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	a, b, c := ids[0], ids[1], ids[2]
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','block fixture',$1) RETURNING id", a).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "member", "member"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	post := func(author int64, text string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3) RETURNING id", room, author, text).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	fromA, fromB := post(a, "words from a"), post(b, "words from b")
	store := postgresTranslationMessages{db: db}
	readable := func(msg, viewer int64) bool {
		t.Helper()
		_, err := store.memberMessage(ctx, msg, viewer, "en")
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			t.Fatal(err)
		}
		return err == nil
	}
	if !readable(fromA, b) || !readable(fromB, a) {
		t.Fatal("members must read each other's messages before a block")
	}
	for _, block := range [][2]int64{{a, b}, {b, a}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", block[0], block[1])
		if readable(fromA, b) || readable(fromB, a) {
			t.Fatalf("blocker %d and blocked %d still translate each other's messages", block[0], block[1])
		}
		// A block that lands while the provider is working stops the save too.
		if err := store.saveMessageTranslation(ctx, fromA, "en", "late", b); !errors.Is(err, errMessageExpired) {
			t.Fatalf("translation saved for a blocked viewer: %v", err)
		}
		if !readable(fromA, c) || !readable(fromB, c) {
			t.Fatal("a block between two members must not hide messages from others")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", block[0], block[1])
	}
	exec("UPDATE conversation_members SET cleared_through_message_id=$1 WHERE conversation_id=$2 AND user_id=$3", fromB, room, c)
	if readable(fromA, c) {
		t.Fatal("a cleared message must not be translatable")
	}
}
