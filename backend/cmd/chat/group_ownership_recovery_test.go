package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

func TestGroupOwnershipCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room := f.group(t, false)
	s := &server{db: f.db, redis: f.rdb}
	f.mux.Handle("PATCH /api/conversations/{id}/members/{userId}", authx.Middleware("synthetic-group-invite-test", http.HandlerFunc(s.updateGroupMemberRole)))
	memberPath := func(actor int) string {
		return fmt.Sprintf("/api/conversations/%d/members/%d", room, f.users[actor])
	}
	exec := func(t *testing.T, query string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, query string) {
		t.Cleanup(func() {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			if _, err := f.db.Exec(ctx, query); err != nil {
				t.Error(err)
			}
		})
	}

	// Subscribe after fixture creation so setup invalidations cannot be
	// mistaken for ownership changes.
	var channels [4]<-chan *redis.Message
	for i := range channels {
		sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
		defer sub.Close()
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	checkEvents := func(t *testing.T, want int) {
		t.Helper()
		for i, ch := range channels {
			marker := fmt.Sprintf("ownership-fixture-%d-%d-%d", room, i, time.Now().UnixNano())
			ctx, cancel := context.WithTimeout(f.ctx, 3*time.Second)
			n, err := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result()
			if err != nil || n < 1 {
				cancel()
				t.Fatal("fixture marker publish failed", err)
			}
			count := 0
		read:
			for {
				select {
				case m, ok := <-ch:
					if !ok || m == nil {
						cancel()
						t.Fatal("fixture subscription closed")
					}
					if m.Payload == marker {
						break read
					}
					var event realtimeEvent
					if json.Unmarshal([]byte(m.Payload), &event) != nil || event.Type != "conversation.updated" || event.ConversationID != room {
						cancel()
						t.Fatalf("unexpected group event for actor %d", i)
					}
					count++
				case <-ctx.Done():
					cancel()
					t.Fatal("fixture marker timeout")
				}
			}
			cancel()
			expected := want
			if i == 3 {
				expected = 0
			}
			if count != expected {
				t.Fatalf("actor %d event count=%d want=%d", i, count, expected)
			}
		}
	}
	type audit struct {
		actor, target int64
		before, after string
	}
	checkState := func(t *testing.T, roles [3]string, audits []audit) {
		t.Helper()
		f.count(t, 3, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1", room)
		f.count(t, 1, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND role='owner'", room)
		for i, want := range roles {
			var got string
			if err := f.db.QueryRow(f.ctx, "SELECT role FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, f.users[i]).Scan(&got); err != nil || got != want {
				t.Fatalf("actor %d role=%s want=%s err=%v", i, got, want, err)
			}
		}
		rows, err := f.db.Query(f.ctx, "SELECT actor_id,target_user_id,details->>'before',details->>'after' FROM group_admin_audit WHERE conversation_id=$1 AND action='member.role.updated' ORDER BY id", room)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		var got []audit
		for rows.Next() {
			var a audit
			if err := rows.Scan(&a.actor, &a.target, &a.before, &a.after); err != nil {
				t.Fatal(err)
			}
			got = append(got, a)
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
		if len(got) != len(audits) {
			t.Fatalf("role audit count=%d want=%d", len(got), len(audits))
		}
		for i, a := range audits {
			if got[i] != a {
				t.Fatalf("role audit %d mismatch", i)
			}
		}
	}
	initial := [3]string{"owner", "admin", "member"}
	checkState(t, initial, nil)
	t.Run("deferred commit fault", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("ownership_recovery_%d", room)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture ownership commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='member.role.updated') EXECUTE FUNCTION %s()", ident, room, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON group_admin_audit")
		w := f.request(t, 0, http.MethodPatch, memberPath(1), `{"role":"owner"}`, 500)
		var response map[string]any
		if json.Unmarshal(w.Body.Bytes(), &response) != nil || response["error"] != "cannot update member role" {
			t.Fatal("unexpected commit-failure response")
		}
		checkState(t, initial, nil)
		checkEvents(t, 0)
		f.request(t, 1, http.MethodPatch, memberPath(2), `{"role":"admin"}`, 403)
		checkState(t, initial, nil)
		checkEvents(t, 0)
	})
	if t.Failed() {
		return
	}
	w := f.request(t, 0, http.MethodPatch, memberPath(1), `{"role":"owner"}`, 200)
	var response struct {
		UserID int64  `json:"userId"`
		Role   string `json:"role"`
	}
	if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.UserID != f.users[1] || response.Role != "owner" {
		t.Fatal("unexpected ownership transfer response")
	}
	transferred := [3]string{"admin", "owner", "member"}
	audits := []audit{{f.users[0], f.users[1], "admin", "owner"}}
	checkState(t, transferred, audits)
	checkEvents(t, 1)
	// A client retry by the former owner cannot reapply the mutation.
	f.request(t, 0, http.MethodPatch, memberPath(1), `{"role":"owner"}`, 403)
	f.request(t, 0, http.MethodPatch, memberPath(2), `{"role":"admin"}`, 403)
	f.request(t, 3, http.MethodPatch, memberPath(2), `{"role":"admin"}`, 403)
	checkState(t, transferred, audits)
	checkEvents(t, 0)
	f.request(t, 1, http.MethodPatch, memberPath(2), `{"role":"admin"}`, 200)
	checkState(t, [3]string{"admin", "owner", "admin"}, append(audits, audit{f.users[1], f.users[2], "member", "admin"}))
	checkEvents(t, 1)
}
