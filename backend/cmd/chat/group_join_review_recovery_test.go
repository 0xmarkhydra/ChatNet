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

func TestGroupJoinReviewCommitRecoveryIntegration(t *testing.T) {
	for _, tc := range []struct {
		name, status string
		approve      bool
	}{
		{"approve", "approved", true},
		{"reject", "rejected", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newInviteIntegrationFixture(t)
			room := f.group(t, true)
			link := f.invite(t, 0, room, 2)
			base := fmt.Sprintf("/api/conversations/%d", room)
			var joined struct {
				Status string `json:"status"`
			}
			if err := json.Unmarshal(f.request(t, 3, http.MethodPost, "/api/group-invites/"+link.Token+"/join", "", 200).Body.Bytes(), &joined); err != nil || joined.Status != "pending" {
				t.Fatal("invite did not produce pending request")
			}
			var requestID int64
			var created time.Time
			if err := f.db.QueryRow(f.ctx, "SELECT id,created_at FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2", room, f.users[3]).Scan(&requestID, &created); err != nil {
				t.Fatal(err)
			}
			path := fmt.Sprintf("%s/join-requests/%d", base, requestID)
			payload := fmt.Sprintf(`{"approve":%t}`, tc.approve)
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
			// Start subscriptions only after the invitation request exists.
			var channels [5]<-chan *redis.Message
			for i := range channels {
				sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
				defer sub.Close()
				if _, err := sub.Receive(f.ctx); err != nil {
					t.Fatal(err)
				}
				channels[i] = sub.Channel()
			}
			checkEvents := func(t *testing.T, approved bool) {
				t.Helper()
				for i, ch := range channels {
					marker := fmt.Sprintf("join-review-fixture-%d-%d-%d", room, i, time.Now().UnixNano())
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
								t.Fatalf("unexpected review event for actor %d", i)
							}
							count++
						case <-ctx.Done():
							cancel()
							t.Fatal("fixture marker timed out")
						}
					}
					cancel()
					want := 0
					if approved && i < 4 {
						want = 1
					}
					if count != want {
						t.Fatalf("actor %d event count=%d want=%d", i, count, want)
					}
				}
			}
			checkState := func(t *testing.T, status string) {
				t.Helper()
				var oldID, invite int64
				var got string
				var original time.Time
				var reviewer *int64
				var reviewed *time.Time
				if err := f.db.QueryRow(f.ctx, "SELECT id,invite_id,status,created_at,reviewed_by,reviewed_at FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2", room, f.users[3]).Scan(&oldID, &invite, &got, &original, &reviewer, &reviewed); err != nil || oldID != requestID || invite != link.ID || got != status || !original.Equal(created) {
					t.Fatalf("request status=%s want=%s err=%v", got, status, err)
				}
				closed := status != "pending"
				if !closed && (reviewer != nil || reviewed != nil) || closed && (reviewer == nil || *reviewer != f.users[1] || reviewed == nil || reviewed.Before(created)) {
					t.Fatal("wrong review metadata")
				}
				members, audits := 0, 0
				if status == "approved" {
					members = 1
				}
				if closed {
					audits = 1
				}
				f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1", link.ID)
				f.count(t, 3+members, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1", room)
				f.count(t, members, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role='member'", room, f.users[3])
				f.count(t, 1, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='join.requested' AND target_user_id=$2", room, f.users[3])
				f.count(t, audits, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action IN ('join.approved','join.rejected')", room)
				f.count(t, audits, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action=$2 AND actor_id=$3 AND target_user_id=$4 AND details->>'requestId'=$5::text", room, "join."+status, f.users[1], f.users[3], fmt.Sprint(requestID))
				var pending []groupJoinRequest
				w := f.request(t, 0, http.MethodGet, base+"/join-requests", "", 200)
				if json.Unmarshal(w.Body.Bytes(), &pending) != nil || len(pending) != 1-audits || !closed && (pending[0].ID != requestID || pending[0].UserID != f.users[3] || !pending[0].CreatedAt.Equal(created)) {
					t.Fatal("pending list does not match durable request")
				}
				access := 403
				if status == "approved" {
					access = 200
				}
				f.request(t, 3, http.MethodGet, base+"/group-settings", "", access)
				f.request(t, 4, http.MethodGet, base+"/group-settings", "", 403)
			}
			checkState(t, "pending")
			t.Run("deferred commit fault", func(t *testing.T) {
				ident := pgx.Identifier{fmt.Sprintf("join_review_recovery_%d", room)}.Sanitize()
				exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture review commit fault'; END $$")
				cleanupSQL(t, "DROP FUNCTION "+ident+"()")
				exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='join.%s') EXECUTE FUNCTION %s()", ident, room, tc.status, ident))
				cleanupSQL(t, "DROP TRIGGER "+ident+" ON group_admin_audit")
				w := f.request(t, 1, http.MethodPost, path, payload, 500)
				var response map[string]any
				if json.Unmarshal(w.Body.Bytes(), &response) != nil || response["error"] != "cannot review request" {
					t.Fatal("unexpected commit-failure response")
				}
				checkState(t, "pending")
				checkEvents(t, false)
			})
			if t.Failed() {
				return
			}
			w := f.request(t, 1, http.MethodPost, path, payload, 200)
			var response struct {
				OK     bool   `json:"ok"`
				Status string `json:"status"`
				UserID int64  `json:"userId"`
			}
			if json.Unmarshal(w.Body.Bytes(), &response) != nil || !response.OK || response.Status != tc.status || response.UserID != f.users[3] {
				t.Fatal("unexpected review response")
			}
			checkState(t, tc.status)
			checkEvents(t, tc.approve)
			f.request(t, 1, http.MethodPost, path, payload, 404)
			checkState(t, tc.status)
			checkEvents(t, false)
		})
	}
}
