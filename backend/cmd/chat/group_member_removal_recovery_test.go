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

func TestGroupMemberRemovalCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room := f.group(t, false)
	exec := func(t *testing.T, query string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, query string, args ...any) {
		t.Cleanup(func() {
			ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			if _, err := f.db.Exec(ctx, query, args...); err != nil {
				t.Error(err)
			}
		})
	}
	cleanupSQL(t, "DELETE FROM call_revocations WHERE conversation_id=$1 AND actor_user_id=$2 AND target_user_id=$3", room, f.users[1], f.users[2])
	var channel, msg int64
	if err := f.db.QueryRow(f.ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'private fixture',$2,true) RETURNING id", room, f.users[0]).Scan(&channel); err != nil {
		t.Fatal(err)
	}
	const text = "Synthetic private message 🧳"
	if err := f.db.QueryRow(f.ctx, "INSERT INTO messages(conversation_id,user_id,text,channel_id) VALUES($1,$2,$3,$4) RETURNING id", room, f.users[0], text, channel).Scan(&msg); err != nil {
		t.Fatal(err)
	}
	for _, actor := range []int{0, 2} {
		exec(t, "INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", channel, room, f.users[actor])
		exec(t, "INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id) VALUES($1,$2,$3,$4)", room, f.users[actor], channel, msg)
		exec(t, "INSERT INTO group_channel_notification_preferences(conversation_id,user_id,channel_id,muted) VALUES($1,$2,$3,true)", room, f.users[actor], channel)
	}
	s := &server{db: f.db, redis: f.rdb}
	f.mux.Handle("DELETE /api/conversations/{id}/members/{userId}", authx.Middleware("synthetic-group-invite-test", http.HandlerFunc(s.removeGroupMember)))
	f.mux.Handle("GET /api/conversations/{id}/messages", authx.Middleware("synthetic-group-invite-test", http.HandlerFunc(s.listMessages)))
	base := fmt.Sprintf("/api/conversations/%d", room)
	target := fmt.Sprintf("%s/members/%d", base, f.users[2])
	history := fmt.Sprintf("%s/messages?channelId=%d", base, channel)
	readHistory := func(t *testing.T, actor int) {
		t.Helper()
		w := f.request(t, actor, http.MethodGet, history, "", 200)
		var messages []message
		if json.Unmarshal(w.Body.Bytes(), &messages) != nil || len(messages) != 1 || messages[0].ID != msg || messages[0].Text != text || messages[0].ChannelID != channel {
			t.Fatalf("private history not preserved for actor %d", actor)
		}
	}

	var channels [4]<-chan *redis.Message
	for i := range channels {
		sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
		defer sub.Close()
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	checkEvents := func(t *testing.T, removed bool) {
		t.Helper()
		for i, ch := range channels {
			marker := fmt.Sprintf("member-removal-fixture-%d-%d-%d", room, i, time.Now().UnixNano())
			ctx, cancel := context.WithTimeout(f.ctx, 3*time.Second)
			n, err := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result()
			if err != nil || n < 1 {
				cancel()
				t.Fatal("fixture marker publish failed", err)
			}
			want := ""
			if removed && i < 3 {
				want = "conversation.updated"
				if i == 2 {
					want = "conversation.removed"
				}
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
					if json.Unmarshal([]byte(m.Payload), &event) != nil || event.Type != want || event.ConversationID != room {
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
			expected := 0
			if want != "" {
				expected = 1
			}
			if count != expected {
				t.Fatalf("actor %d event count=%d want=%d", i, count, expected)
			}
		}
	}
	checkState := func(t *testing.T, removed bool) {
		t.Helper()
		membership, sideEffects := 1, 0
		if removed {
			membership, sideEffects = 0, 1
		}
		f.count(t, 2+membership, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1", room)
		f.count(t, 1, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role='owner'", room, f.users[0])
		f.count(t, 1, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role='admin'", room, f.users[1])
		f.count(t, membership, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role='member'", room, f.users[2])
		for _, actor := range []int{0, 2} {
			want := 1
			if actor == 2 {
				want = membership
			}
			f.count(t, want, "SELECT count(*) FROM group_channel_members WHERE conversation_id=$1 AND channel_id=$2 AND user_id=$3", room, channel, f.users[actor])
			f.count(t, want, "SELECT count(*) FROM group_channel_reads WHERE conversation_id=$1 AND channel_id=$2 AND user_id=$3 AND last_read_message_id=$4", room, channel, f.users[actor], msg)
			f.count(t, want, "SELECT count(*) FROM group_channel_notification_preferences WHERE conversation_id=$1 AND channel_id=$2 AND user_id=$3 AND muted", room, channel, f.users[actor])
		}
		f.count(t, 1, "SELECT count(*) FROM messages WHERE id=$1 AND conversation_id=$2 AND channel_id=$3 AND text=$4", msg, room, channel, text)
		f.count(t, sideEffects, "SELECT count(*) FROM call_revocations WHERE conversation_id=$1", room)
		f.count(t, sideEffects, "SELECT count(*) FROM call_revocations WHERE conversation_id=$1 AND reason='member_removed' AND actor_user_id=$2 AND target_user_id=$3 AND processed_at IS NULL AND attempts=0", room, f.users[1], f.users[2])
		f.count(t, sideEffects, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='member.removed'", room)
		f.count(t, sideEffects, "SELECT count(*) FROM group_admin_audit a JOIN users u ON u.id=a.target_user_id WHERE a.conversation_id=$1 AND a.action='member.removed' AND a.actor_id=$2 AND a.target_user_id=$3 AND a.details->>'username'=u.username", room, f.users[1], f.users[2])
		readHistory(t, 0)
		if removed {
			f.request(t, 2, http.MethodGet, history, "", 403)
		} else {
			readHistory(t, 2)
		}
		f.request(t, 1, http.MethodGet, history, "", 404)
		f.request(t, 3, http.MethodGet, history, "", 403)
	}
	checkState(t, false)
	t.Run("deferred commit fault", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("removal_recovery_%d", room)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture removal commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='member.removed') EXECUTE FUNCTION %s()", ident, room, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON group_admin_audit")
		w := f.request(t, 1, http.MethodDelete, target, "", 500)
		var response map[string]any
		if json.Unmarshal(w.Body.Bytes(), &response) != nil || response["error"] != "cannot remove group member" {
			t.Fatal("unexpected commit-failure response")
		}
		checkState(t, false)
		checkEvents(t, false)
	})
	if t.Failed() {
		return
	}
	w := f.request(t, 1, http.MethodDelete, target, "", 200)
	var response struct {
		OK     bool  `json:"ok"`
		UserID int64 `json:"userId"`
		Left   bool  `json:"left"`
	}
	if json.Unmarshal(w.Body.Bytes(), &response) != nil || !response.OK || response.UserID != f.users[2] || response.Left {
		t.Fatal("unexpected removal response")
	}
	checkState(t, true)
	checkEvents(t, true)
	f.request(t, 1, http.MethodDelete, target, "", 404)
	checkState(t, true)
	checkEvents(t, false)
}
