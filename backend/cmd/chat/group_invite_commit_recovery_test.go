package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

func TestGroupInviteCommitRecoveryIntegration(t *testing.T) {
	for _, tc := range []struct {
		name, status, action string
		approval             bool
	}{
		{"direct", "member", "member.joined", false},
		{"pending", "pending", "join.requested", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newInviteIntegrationFixture(t)
			room := f.group(t, tc.approval)
			link := f.invite(t, 0, room, 2)
			path := "/api/group-invites/" + link.Token
			base := fmt.Sprintf("/api/conversations/%d", room)
			exec := func(t *testing.T, query string) {
				t.Helper()
				if _, err := f.db.Exec(f.ctx, query); err != nil {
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
			var channels [5]<-chan *redis.Message
			for i := range channels {
				sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
				defer sub.Close()
				if _, err := sub.Receive(f.ctx); err != nil {
					t.Fatal(err)
				}
				channels[i] = sub.Channel()
			}
			checkEvents := func(t *testing.T, recipients int) {
				t.Helper()
				for i, ch := range channels {
					marker := fmt.Sprintf("invite-recovery-fixture-%d-%d-%d", room, i, time.Now().UnixNano())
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
								t.Fatalf("unexpected join event for actor %d", i)
							}
							count++
						case <-ctx.Done():
							cancel()
							t.Fatal("fixture marker timed out")
						}
					}
					cancel()
					want := 0
					if !tc.approval && i < recipients {
						want = 1
					}
					if count != want {
						t.Fatalf("actor %d event count=%d want=%d", i, count, want)
					}
				}
			}
			checkState := func(t *testing.T, uses int) {
				t.Helper()
				f.count(t, uses, "SELECT use_count FROM group_invite_links WHERE id=$1 AND max_uses=2 AND revoked_at IS NULL", link.ID)
				members, pending := uses, 0
				if tc.approval {
					members, pending = 0, uses
				}
				f.count(t, 3+members, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1", room)
				f.count(t, pending, "SELECT count(*) FROM group_join_requests WHERE conversation_id=$1", room)
				f.count(t, uses, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action IN ('member.joined','join.requested')", room)
				for i := 3; i < 5; i++ {
					m, p, a := 0, 0, 0
					if i-3 < uses {
						a = 1
						if tc.approval {
							p = 1
						} else {
							m = 1
						}
					}
					f.count(t, m, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role='member'", room, f.users[i])
					f.count(t, p, "SELECT count(*) FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND invite_id=$3 AND status='pending' AND reviewed_by IS NULL AND reviewed_at IS NULL", room, f.users[i], link.ID)
					f.count(t, a, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action=$2 AND actor_id=$3 AND target_user_id=$3 AND details->>'inviteId'=$4::text", room, tc.action, f.users[i], fmt.Sprint(link.ID))
					access := 403
					if m == 1 {
						access = 200
					}
					f.request(t, i, http.MethodGet, base+"/group-settings", "", access)
					if uses == 2 {
						f.request(t, i, http.MethodGet, path, "", 410)
					} else {
						var preview struct {
							Member   bool `json:"isMember"`
							Pending  bool `json:"pending"`
							Approval bool `json:"requireApproval"`
							Count    int  `json:"memberCount"`
						}
						w := f.request(t, i, http.MethodGet, path, "", 200)
						if json.Unmarshal(w.Body.Bytes(), &preview) != nil || preview.Member != (m == 1) || preview.Pending != (p == 1) || preview.Approval != tc.approval || preview.Count != 3+members {
							t.Fatalf("invite preview mismatch actor %d", i)
						}
					}
				}
			}
			join := func(t *testing.T, actor int) {
				t.Helper()
				w := f.request(t, actor, http.MethodPost, path+"/join", "", 200)
				var response struct {
					ConversationID int64  `json:"conversationId"`
					Status         string `json:"status"`
				}
				if json.Unmarshal(w.Body.Bytes(), &response) != nil || response.ConversationID != room || response.Status != tc.status {
					t.Fatalf("unexpected join response actor %d", actor)
				}
			}
			checkState(t, 0)
			t.Run("deferred commit fault", func(t *testing.T) {
				ident := pgx.Identifier{fmt.Sprintf("invite_recovery_%d", room)}.Sanitize()
				exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture invite commit fault'; END $$")
				cleanupSQL(t, "DROP FUNCTION "+ident+"()")
				exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='%s' AND NEW.target_user_id=%d) EXECUTE FUNCTION %s()", ident, room, tc.action, f.users[3], ident))
				cleanupSQL(t, "DROP TRIGGER "+ident+" ON group_admin_audit")
				w := f.request(t, 3, http.MethodPost, path+"/join", "", 500)
				var response map[string]any
				if json.Unmarshal(w.Body.Bytes(), &response) != nil || response["error"] != "cannot join group" {
					t.Fatal("unexpected commit-failure response")
				}
				checkState(t, 0)
				checkEvents(t, 0)
			})
			if t.Failed() {
				return
			}
			join(t, 3)
			checkState(t, 1)
			checkEvents(t, 4)
			join(t, 3)
			checkState(t, 1)
			checkEvents(t, 0)
			join(t, 4)
			checkState(t, 2)
			checkEvents(t, 5)
			// Exhaustion is checked before existing-member/pending status.
			// The established API response is 410 without any additional use.
			f.request(t, 3, http.MethodPost, path+"/join", "", 410)
			f.request(t, 4, http.MethodPost, path+"/join", "", 410)
			checkState(t, 2)
			checkEvents(t, 0)
		})
	}
}
