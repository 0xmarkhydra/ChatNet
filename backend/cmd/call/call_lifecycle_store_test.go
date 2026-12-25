package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Covers the SQL behind start, join, decline and finish against a real schema.
func TestCallLifecycleStoreIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	store := (&server{db: db}).callLifecycle()
	ids := [3]int64{}
	for i := range ids {
		username := fmt.Sprintf("call_life_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
            VALUES($1,$2,'!',$2) RETURNING id`, username+"@example.invalid", username).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	var groupID int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by)
         VALUES('group','life',$1) RETURNING id`, ids[0]).Scan(&groupID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", groupID)
	for _, id := range ids {
		if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')`, groupID, id); err != nil {
			t.Fatal(err)
		}
	}
	suffix := fmt.Sprint(time.Now().UnixNano())
	invites := []callInvite{{UserID: ids[0], Role: "host", Joined: true}, {UserID: ids[1], Role: "participant"}, {UserID: ids[2], Role: "participant"}}
	call, err := store.create(ctx, callSession{ID: "call_life_" + suffix, ConversationID: groupID, CreatedBy: ids[0], MediaType: "audio", RoomName: "cn_life_" + suffix}, invites)
	if err != nil || call.Status != "ringing" || call.CreatedAt.IsZero() {
		t.Fatalf("create = %+v, %v", call, err)
	}
	if _, err := store.create(ctx, callSession{ID: "call_life2_" + suffix, ConversationID: groupID, CreatedBy: ids[1], MediaType: "audio", RoomName: "cn_life2_" + suffix}, invites[1:]); !errors.Is(err, errCallAlreadyActive) {
		t.Fatalf("second active call: %v", err)
	}

	if err := store.join(ctx, call.ID, ids[1], nil); err != nil {
		t.Fatalf("join: %v", err)
	}
	store.markActive(ctx, call.ID)

	// ids[2] blocks ids[1], who is already in the room: the join must be refused.
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[2], ids[1]); err != nil {
		t.Fatal(err)
	}
	if err := store.join(ctx, call.ID, ids[2], nil); !errors.Is(err, errJoinBlockedConflict) {
		t.Fatalf("blocked join: %v", err)
	}
	if err := store.decline(ctx, call.ID, ids[2]); err != nil {
		t.Fatal(err)
	}
	if err := store.join(ctx, call.ID, ids[2], nil); !errors.Is(err, errJoinBlockedConflict) && !errors.Is(err, errJoinFailed) {
		t.Fatalf("declined participant joined: %v", err)
	}

	if changed, err := store.finish(ctx, &call, "ended"); err != nil || !changed || call.EndedAt == nil {
		t.Fatalf("finish changed=%t ended_at=%v error=%v", changed, call.EndedAt, err)
	}
	firstEndedAt := *call.EndedAt
	if changed, err := store.finish(ctx, &call, "ended"); err != nil || changed || call.EndedAt == nil || !firstEndedAt.Equal(*call.EndedAt) {
		t.Fatalf("repeat finish changed=%t ended_at=%v error=%v", changed, call.EndedAt, err)
	}
	if changed, err := store.finish(ctx, &call, "cancelled"); err != nil || changed || call.Status != "ended" || call.EndedAt == nil || !firstEndedAt.Equal(*call.EndedAt) {
		t.Fatalf("late competing finish changed=%t status=%s ended_at=%v error=%v", changed, call.Status, call.EndedAt, err)
	}
	var status string
	var open, queued int
	if err := db.QueryRow(ctx, `SELECT status,
		(SELECT COUNT(*) FROM call_participants WHERE call_id=$1 AND left_at IS NULL),
		(SELECT COUNT(*) FROM call_revocations WHERE call_id=$1 AND reason='call_finished')
		FROM call_sessions WHERE id=$1`, call.ID).Scan(&status, &open, &queued); err != nil {
		t.Fatal(err)
	}
	if status != "ended" || open != 0 || queued != 1 {
		t.Fatalf("after finish status=%s open=%d queued=%d", status, open, queued)
	}
	if err := store.join(ctx, call.ID, ids[1], nil); !errors.Is(err, errJoinNotAllowed) {
		t.Fatalf("join after finish: %v", err)
	}
}
