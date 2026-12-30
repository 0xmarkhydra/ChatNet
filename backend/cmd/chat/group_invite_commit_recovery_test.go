package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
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

func TestGroupInviteCreateRevokeCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room := f.group(t, false)
	base := fmt.Sprintf("/api/conversations/%d", room)
	listPath := base + "/invites"
	const secret = "invite-lifecycle-recovery-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := f.db.Exec(f.ctx, sql, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(id int64) string {
		t.Helper()
		var name string
		if e := f.db.QueryRow(f.ctx, "SELECT username FROM users WHERE id=$1", id).Scan(&name); e != nil {
			t.Fatal(e)
		}
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	for i, id := range f.users {
		f.tokens[i] = session(id)
	}
	originalOwner := f.tokens[0]
	secondOwner := session(f.users[0])
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	f.mux = http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"POST /api/conversations/{id}/invites":              s.createGroupInvite,
		"GET /api/conversations/{id}/invites":               s.listGroupInvites,
		"DELETE /api/conversations/{id}/invites/{inviteId}": s.revokeGroupInvite,
		"GET /api/group-invites/{token}":                    s.previewGroupInvite,
		"POST /api/group-invites/{token}/join":              s.joinGroupInvite,
		"GET /api/conversations/{id}/admin-audit":           s.listGroupAudit,
	} {
		f.mux.Handle(route, authx.SessionMiddleware(secret, f.db, h))
	}
	keeper := f.invite(t, 1, room, 3)
	keeperPath := "/api/group-invites/" + keeper.Token
	events := inviteFixtureEvents(t, f, room)
	snapshot := func() string {
		t.Helper()
		var state string
		if e := f.db.QueryRow(f.ctx, `SELECT jsonb_build_object(
  'links',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY id),'[]') FROM group_invite_links l WHERE conversation_id=$1),
  'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1),
  'audit',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_admin_audit a WHERE conversation_id=$1),
  'requests',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY id),'[]') FROM group_join_requests r WHERE conversation_id=$1))::text`, room).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	views := func() [4]string {
		t.Helper()
		return [4]string{
			f.request(t, 0, "GET", listPath, "", 200).Body.String(),
			f.request(t, 1, "GET", listPath, "", 200).Body.String(),
			f.request(t, 0, "GET", base+"/admin-audit", "", 200).Body.String(),
			f.request(t, 4, "GET", keeperPath, "", 200).Body.String(),
		}
	}
	fault := func(table, operation, action, method, endpoint, body string, check func()) {
		t.Helper()
		before, prior := snapshot(), views()
		ident := fmt.Sprintf("invite_lifecycle_commit_%d", room)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture invite lifecycle failure'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		predicate := fmt.Sprintf("NEW.conversation_id=%d", room)
		if table == "group_admin_audit" {
			predicate += " AND NEW.action='" + action + "'"
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, operation, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		w := f.request(t, 0, method, endpoint, body, 500)
		if strings.Contains(w.Body.String(), `"token"`) || snapshot() != before || views() != prior {
			t.Fatal("failed invite mutation changed durable state or exposed a token")
		}
		if check != nil {
			check()
		}
		events(false)
	}
	const createBody = `{"expiresInHours":1,"maxUses":2}`
	fault("group_invite_links", "INSERT", "invite.created", "POST", listPath, createBody, nil)
	fault("group_admin_audit", "INSERT", "invite.created", "POST", listPath, createBody, nil)
	f.tokens[0] = secondOwner
	link := f.invite(t, 0, room, 2)
	events(false)
	linkPath := "/api/group-invites/" + link.Token
	revokePath := fmt.Sprintf("%s/%d", listPath, link.ID)
	f.tokens[0] = originalOwner
	f.request(t, 4, "GET", linkPath, "", 200)
	var joined struct {
		Status string `json:"status"`
	}
	if e := json.Unmarshal(f.request(t, 3, "POST", linkPath+"/join", "", 200).Body.Bytes(), &joined); e != nil || joined.Status != "member" {
		t.Fatal("join failed", e)
	}
	events(true)
	checkActive := func() {
		t.Helper()
		f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1 AND revoked_at IS NULL", link.ID)
		f.request(t, 4, "GET", linkPath, "", 200)
		f.request(t, 3, "GET", linkPath, "", 200)
		f.count(t, 1, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, f.users[3])
	}
	checkActive()
	fault("group_invite_links", "UPDATE", "invite.revoked", "DELETE", revokePath, "", checkActive)
	fault("group_admin_audit", "INSERT", "invite.revoked", "DELETE", revokePath, "", checkActive)
	prior := snapshot()
	f.request(t, 2, "DELETE", revokePath, "", 403)
	events(false)
	if snapshot() != prior {
		t.Fatal("denied revoke changed state")
	}
	f.tokens[0] = secondOwner
	f.request(t, 0, "DELETE", revokePath, "", 200)
	events(false)
	f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1 AND revoked_at IS NOT NULL", link.ID)
	f.count(t, 1, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, f.users[3])
	for _, actor := range []int{3, 4} {
		f.request(t, actor, "GET", linkPath, "", 410)
		f.request(t, actor, "POST", linkPath+"/join", "", 410)
	}
	f.request(t, 0, "DELETE", revokePath, "", 404)
	events(false)
	f.count(t, 2, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='invite.created'", room)
	f.count(t, 1, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='invite.revoked' AND details->>'inviteId'=$2::text", room, fmt.Sprint(link.ID))
	f.count(t, 0, "SELECT use_count FROM group_invite_links WHERE id=$1 AND revoked_at IS NULL", keeper.ID)
	final := views()
	for _, v := range final[:3] {
		if strings.Contains(v, keeper.Token) || strings.Contains(v, link.Token) || strings.Contains(v, `"token_hash"`) || strings.Contains(v, `"token"`) {
			t.Fatal("invite token leaked in list/audit")
		}
	}
	f.tokens[0] = originalOwner
	if views() != final {
		t.Fatal("owner sessions disagree on invitation list")
	}
	before := snapshot()
	if e := database.Migrate(f.ctx, f.db); e != nil {
		t.Fatal(e)
	}
	if snapshot() != before || views() != final {
		t.Fatal("migration replay altered invite ledger")
	}
	f.request(t, 4, "GET", keeperPath, "", 200)
}
