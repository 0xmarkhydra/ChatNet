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
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type inviteIntegrationFixture struct {
	ctx    context.Context
	db     *pgxpool.Pool
	rdb    *redis.Client
	mux    *http.ServeMux
	users  [5]int64
	tokens [5]string
	app    string
}

func newInviteIntegrationFixture(t *testing.T) *inviteIntegrationFixture {
	t.Helper()
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable test database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	t.Cleanup(cancel)
	app := fmt.Sprintf("invite_fixture_%d", time.Now().UnixNano())
	cfg.ConnConfig.RuntimeParams["application_name"] = app
	cfg.MaxConns = 8
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	t.Cleanup(func() { rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	f := &inviteIntegrationFixture{ctx: ctx, db: db, rdb: rdb, mux: http.NewServeMux(), app: app}
	const secret = "synthetic-group-invite-test"
	for i := range f.users {
		name := fmt.Sprintf("%s_%d", app, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&f.users[i]); err != nil {
			t.Fatal(err)
		}
		id := f.users[i]
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) })
		f.tokens[i], err = authx.Sign(secret, id, name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb}
	for route, h := range map[string]http.HandlerFunc{
		"GET /api/conversations/{id}/group-settings":             s.getGroupSettings,
		"PATCH /api/conversations/{id}/group-settings":           s.patchGroupSettings,
		"POST /api/conversations/{id}/invites":                   s.createGroupInvite,
		"GET /api/conversations/{id}/invites":                    s.listGroupInvites,
		"DELETE /api/conversations/{id}/invites/{inviteId}":      s.revokeGroupInvite,
		"GET /api/group-invites/{token}":                         s.previewGroupInvite,
		"POST /api/group-invites/{token}/join":                   s.joinGroupInvite,
		"GET /api/conversations/{id}/join-requests":              s.listGroupJoinRequests,
		"POST /api/conversations/{id}/join-requests/{requestId}": s.reviewGroupJoinRequest,
		"GET /api/conversations/{id}/admin-audit":                s.listGroupAudit,
	} {
		f.mux.Handle(route, authx.Middleware(secret, h))
	}
	return f
}

func (f *inviteIntegrationFixture) group(t *testing.T, approval bool) int64 {
	t.Helper()
	var id int64
	if err := f.db.QueryRow(f.ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Invite fixture',$1) RETURNING id", f.users[0]).Scan(&id); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { f.db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", id) })
	for i, role := range []string{"owner", "admin", "member"} {
		if _, err := f.db.Exec(f.ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", id, f.users[i], role); err != nil {
			t.Fatal(err)
		}
	}
	f.request(t, 0, "PATCH", fmt.Sprintf("/api/conversations/%d/group-settings", id), fmt.Sprintf(`{"requireApproval":%t}`, approval), 200)
	return id
}

func (f *inviteIntegrationFixture) call(ctx context.Context, actor int, method, path, body string) *httptest.ResponseRecorder {
	r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
	r.Header.Set("Authorization", "Bearer "+f.tokens[actor])
	w := httptest.NewRecorder()
	f.mux.ServeHTTP(w, r)
	return w
}

func (f *inviteIntegrationFixture) request(t *testing.T, actor int, method, path, body string, want int) *httptest.ResponseRecorder {
	t.Helper()
	w := f.call(f.ctx, actor, method, path, body)
	if w.Code != want {
		t.Fatalf("actor %d %s: status %d want %d", actor, method, w.Code, want)
	}
	return w
}

type testGroupInvite struct {
	ID    int64  `json:"id"`
	Token string `json:"token"`
}

func (f *inviteIntegrationFixture) invite(t *testing.T, actor int, group int64, uses int) testGroupInvite {
	t.Helper()
	w := f.request(t, actor, "POST", fmt.Sprintf("/api/conversations/%d/invites", group), fmt.Sprintf(`{"expiresInHours":1,"maxUses":%d}`, uses), 201)
	var link testGroupInvite
	if err := json.Unmarshal(w.Body.Bytes(), &link); err != nil || link.ID == 0 || len(link.Token) != 64 {
		t.Fatal("invalid invitation response")
	}
	var hash string
	if err := f.db.QueryRow(f.ctx, "SELECT token_hash FROM group_invite_links WHERE id=$1", link.ID).Scan(&hash); err != nil {
		t.Fatal(err)
	}
	want, valid := inviteHash(link.Token)
	if !valid || hash != want || hash == link.Token {
		t.Fatal("invitation token not stored as hash")
	}
	return link
}

func (f *inviteIntegrationFixture) count(t *testing.T, want int, query string, args ...any) {
	t.Helper()
	var got int
	if err := f.db.QueryRow(f.ctx, query, args...).Scan(&got); err != nil || got != want {
		t.Fatalf("count %d want %d, err=%v", got, want, err)
	}
}

// Subscribe to every actor before the join, then delimit events only after
// the synchronous handlers return. Pending joins must not leak to any actor.
func inviteFixtureEvents(t *testing.T, f *inviteIntegrationFixture, group int64) func(bool) {
	t.Helper()
	channels := make([]string, len(f.users))
	for i, id := range f.users {
		channels[i] = userChannel(id)
	}
	sub := f.rdb.Subscribe(f.ctx, channels...)
	t.Cleanup(func() { sub.Close() })
	for range channels {
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
	}
	return func(joined bool) {
		t.Helper()
		expected := map[string]bool{}
		if joined {
			for _, channel := range channels[:4] {
				expected[channel] = true
			}
		}
		ctx, cancel := context.WithTimeout(f.ctx, 3*time.Second)
		defer cancel()
		marker := "invite-fixture-" + uuid.NewString()
		if n, err := f.rdb.Publish(ctx, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		for {
			msg, err := sub.ReceiveMessage(ctx)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var ev realtimeEvent
			if !expected[msg.Channel] || json.Unmarshal([]byte(msg.Payload), &ev) != nil || ev != (realtimeEvent{Type: "conversation.updated", ConversationID: group}) {
				t.Fatal("unexpected or duplicate join event")
			}
			delete(expected, msg.Channel)
		}
		if len(expected) != 0 {
			t.Fatalf("missing %d join events", len(expected))
		}
	}
}

func TestGroupInviteConcurrentSameUserIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	for _, approval := range []bool{false, true} {
		t.Run(fmt.Sprintf("approval=%t", approval), func(t *testing.T) {
			group := f.group(t, approval)
			a, b := f.invite(t, 0, group, 0), f.invite(t, 0, group, 0)
			checkEvents := inviteFixtureEvents(t, f, group)
			table := "conversation_members"
			action, status := "member.joined", "member"
			if approval {
				table = "group_join_requests"
				action, status = "join.requested", "pending"
			}
			tx, err := f.db.Begin(f.ctx)
			if err != nil {
				t.Fatal(err)
			}
			defer tx.Rollback(context.Background())
			if _, err = tx.Exec(f.ctx, "LOCK TABLE "+table+" IN SHARE MODE"); err != nil {
				t.Fatal(err)
			}
			ctx, cancel := context.WithTimeout(f.ctx, 15*time.Second)
			defer cancel()
			results := make(chan *httptest.ResponseRecorder, 2)
			for _, link := range []testGroupInvite{a, b} {
				go func() { results <- f.call(ctx, 3, "POST", "/api/group-invites/"+link.Token+"/join", "") }()
			}
			// Wait for one insert to be blocked by the table lock and the other
			// request to be waiting (on the table or the group serialization lock).
			deadline := time.Now().Add(6 * time.Second)
			var inserts, waiting int
			for {
				err = f.db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM pg_locks l JOIN pg_stat_activity a ON a.pid=l.pid
   WHERE a.application_name=$1 AND l.relation=$2::regclass AND l.mode='RowExclusiveLock' AND NOT l.granted),
 (SELECT count(*) FROM pg_stat_activity WHERE application_name=$1 AND wait_event_type='Lock')`, f.app, table).Scan(&inserts, &waiting)
				if err != nil {
					t.Fatal(err)
				}
				if inserts >= 1 && waiting >= 2 {
					break
				}
				if time.Now().After(deadline) {
					t.Fatalf("concurrent requests did not reach lock barrier: insert=%d waiting=%d", inserts, waiting)
				}
				time.Sleep(10 * time.Millisecond)
			}
			t.Logf("lock barrier inserts=%d waiting=%d", inserts, waiting)
			if err = tx.Commit(ctx); err != nil {
				t.Fatal(err)
			}
			for i := 0; i < 2; i++ {
				select {
				case w := <-results:
					if w.Code != 200 {
						t.Fatalf("join status=%d", w.Code)
					}
					var body struct {
						Status         string `json:"status"`
						ConversationID int64  `json:"conversationId"`
					}
					if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || body.Status != status || body.ConversationID != group {
						t.Fatal("wrong join result")
					}
				case <-ctx.Done():
					t.Fatal("join timed out")
				}
			}
			f.count(t, 1, "SELECT count(*) FROM "+table+" WHERE conversation_id=$1 AND user_id=$2", group, f.users[3])
			var uses, audits int
			if err = f.db.QueryRow(f.ctx, `SELECT (SELECT COALESCE(sum(use_count),0) FROM group_invite_links WHERE conversation_id=$1),
 (SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action=$2 AND target_user_id=$3)`, group, action, f.users[3]).Scan(&uses, &audits); err != nil {
				t.Fatal(err)
			}
			if uses != 1 || audits != 1 {
				t.Fatalf("one join must consume one use and audit: uses=%d audits=%d", uses, audits)
			}
			checkEvents(!approval)

		})
	}
}

func TestGroupInviteLifecycleIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	linkPath := func(link testGroupInvite) string { return "/api/group-invites/" + link.Token }
	base := func(id int64) string { return fmt.Sprintf("/api/conversations/%d", id) }
	join := func(t *testing.T, actor int, link testGroupInvite, wantStatus string) {
		t.Helper()
		w := f.request(t, actor, "POST", linkPath(link)+"/join", "", 200)
		var body struct {
			Status string `json:"status"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || body.Status != wantStatus {
			t.Fatal("wrong invitation join status")
		}
	}
	preview := func(t *testing.T, actor int, link testGroupInvite, member, pending, approval bool) {
		t.Helper()
		w := f.request(t, actor, "GET", linkPath(link), "", 200)
		var body struct {
			Member   bool `json:"isMember"`
			Pending  bool `json:"pending"`
			Approval bool `json:"requireApproval"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &body); err != nil || body.Member != member || body.Pending != pending || body.Approval != approval {
			t.Fatal("wrong invitation preview state")
		}
	}
	t.Run("permissions and invalid or unavailable links", func(t *testing.T) {
		group := f.group(t, false)
		path := base(group)
		for _, body := range []string{`{}`, `{"expiresInHours":0}`, `{"expiresInHours":721}`, `{"expiresInHours":1,"maxUses":-1}`, `{"expiresInHours":1,"maxUses":10001}`, `{`} {
			f.request(t, 0, "POST", path+"/invites", body, 400)
		}
		for _, actor := range []int{2, 3, 4} {
			f.request(t, actor, "POST", path+"/invites", `{"expiresInHours":1}`, 403)
			f.request(t, actor, "GET", path+"/invites", "", 403)
			f.request(t, actor, "GET", path+"/admin-audit", "", 403)
		}
		f.request(t, 0, "POST", path+"/invites", `{"expiresInHours":720,"maxUses":10000}`, 201)
		admin := f.invite(t, 1, group, 0)
		f.request(t, 0, "PATCH", path+"/group-settings", `{"whoCanInvite":"everyone"}`, 200)
		member := f.invite(t, 2, group, 0)
		f.request(t, 2, "DELETE", fmt.Sprintf("%s/invites/%d", path, admin.ID), "", 403)
		f.request(t, 2, "DELETE", fmt.Sprintf("%s/invites/%d", path, member.ID), "", 200)
		f.request(t, 2, "DELETE", fmt.Sprintf("%s/invites/%d", path, member.ID), "", 404)
		for _, method := range []string{"GET", "POST"} {
			suffix := ""
			if method == "POST" {
				suffix = "/join"
			}
			f.request(t, 3, method, linkPath(member)+suffix, "", 410)
			f.request(t, 3, method, "/api/group-invites/bad"+suffix, "", 404)
			f.request(t, 3, method, "/api/group-invites/"+strings.Repeat("0", 64)+suffix, "", 410)
		}
		if _, err := f.db.Exec(f.ctx, "UPDATE group_invite_links SET expires_at=now()-interval '1 second' WHERE id=$1", admin.ID); err != nil {
			t.Fatal(err)
		}
		f.request(t, 3, "GET", linkPath(admin), "", 410)
		f.request(t, 3, "POST", linkPath(admin)+"/join", "", 410)
		for _, endpoint := range []string{"/invites", "/admin-audit"} {
			body := f.request(t, 0, "GET", path+endpoint, "", 200).Body.String()
			for _, token := range []string{member.Token, admin.Token} {
				if strings.Contains(body, token) {
					t.Fatal("plaintext invite token leaked")
				}
			}
			if strings.Contains(body, `"token"`) || strings.Contains(body, `"token_hash"`) {
				t.Fatal("token field leaked")
			}
		}
		f.request(t, 0, "GET", path+"/admin-audit?before=0", "", 400)
		f.count(t, 0, "SELECT COALESCE(sum(use_count),0) FROM group_invite_links WHERE conversation_id=$1", group)
	})
	t.Run("membership and capacity", func(t *testing.T) {
		group := f.group(t, false)
		open := f.invite(t, 0, group, 0)
		preview(t, 3, open, false, false, false)
		preview(t, 0, open, true, false, false)
		join(t, 0, open, "member")
		join(t, 3, open, "member")
		join(t, 3, open, "member")
		preview(t, 3, open, true, false, false)
		f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1", open.ID)
		f.count(t, 1, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='member.joined'", group)
		group = f.group(t, false)
		limited := f.invite(t, 0, group, 1)
		results := make(chan int, 2)
		ctx, cancel := context.WithTimeout(f.ctx, 10*time.Second)
		defer cancel()
		for _, actor := range []int{3, 4} {
			go func() { results <- f.call(ctx, actor, "POST", linkPath(limited)+"/join", "").Code }()
		}
		var accepted, exhausted int
		for i := 0; i < 2; i++ {
			select {
			case code := <-results:
				if code == 200 {
					accepted++
				} else if code == 410 {
					exhausted++
				} else {
					t.Fatalf("unexpected join status %d", code)
				}
			case <-ctx.Done():
				t.Fatal("capacity race timed out")
			}
		}
		if accepted != 1 || exhausted != 1 {
			t.Fatalf("accepted=%d exhausted=%d", accepted, exhausted)
		}
		f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1", limited.ID)
		f.count(t, 4, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1", group)
		f.request(t, 3, "GET", linkPath(limited), "", 410)
	})
	t.Run("approval rejection and retry", func(t *testing.T) {
		group := f.group(t, true)
		path := base(group)
		link := f.invite(t, 0, group, 0)
		join(t, 3, link, "pending")
		join(t, 3, link, "pending")
		preview(t, 3, link, false, true, true)
		f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1", link.ID)
		f.count(t, 0, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, f.users[3])
		requests := func(t *testing.T) []groupJoinRequest {
			t.Helper()
			var got []groupJoinRequest
			if err := json.Unmarshal(f.request(t, 0, "GET", path+"/join-requests", "", 200).Body.Bytes(), &got); err != nil {
				t.Fatal(err)
			}
			return got
		}
		list := requests(t)
		if len(list) != 1 || list[0].UserID != f.users[3] {
			t.Fatal("wrong pending request")
		}
		review := fmt.Sprintf("%s/join-requests/%d", path, list[0].ID)
		f.request(t, 0, "PATCH", path+"/group-settings", `{"adminCanApprove":false}`, 200)
		for _, actor := range []int{1, 2, 3} {
			f.request(t, actor, "GET", path+"/join-requests", "", 403)
			f.request(t, actor, "POST", review, `{"approve":true}`, 403)
		}
		f.request(t, 0, "POST", review, `{`, 400)
		f.request(t, 0, "POST", review, `{"approve":false}`, 200)
		f.request(t, 0, "POST", review, `{"approve":true}`, 404)
		preview(t, 3, link, false, false, true)
		if len(requests(t)) != 0 {
			t.Fatal("rejected request remains pending")
		}
		join(t, 3, link, "pending")
		list = requests(t)
		if len(list) != 1 || list[0].ID == 0 {
			t.Fatal("missing retried pending request")
		}
		review = fmt.Sprintf("%s/join-requests/%d", path, list[0].ID)
		f.request(t, 0, "PATCH", path+"/group-settings", `{"adminCanApprove":true}`, 200)
		f.request(t, 1, "POST", review, `{"approve":true}`, 200)
		f.request(t, 1, "POST", review, `{"approve":true}`, 404)
		preview(t, 3, link, true, false, true)
		join(t, 3, link, "member")
		f.count(t, 2, "SELECT use_count FROM group_invite_links WHERE id=$1", link.ID)
		f.count(t, 1, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, f.users[3])
		f.count(t, 1, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='join.approved'", group)
		f.count(t, 1, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='join.rejected'", group)
	})
}

// A join waiting behind the owner's settings change must use the committed
// approval policy, not the policy observed before the wait.
func TestGroupInviteApprovalSnapshotIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	group := f.group(t, false)
	link := f.invite(t, 0, group, 0)
	checkEvents := inviteFixtureEvents(t, f, group)
	tx, err := f.db.Begin(f.ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())
	var locked int64
	if err = tx.QueryRow(f.ctx, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", group).Scan(&locked); err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(f.ctx, 15*time.Second)
	defer cancel()
	result := make(chan *httptest.ResponseRecorder, 1)
	go func() { result <- f.call(ctx, 3, "POST", "/api/group-invites/"+link.Token+"/join", "") }()
	deadline := time.Now().Add(6 * time.Second)
	for {
		var waiting int
		if err = f.db.QueryRow(ctx, "SELECT count(*) FROM pg_stat_activity WHERE application_name=$1 AND wait_event_type='Lock'", f.app).Scan(&waiting); err != nil {
			t.Fatal(err)
		}
		if waiting >= 1 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("join did not wait behind group lock")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if _, err = tx.Exec(ctx, "UPDATE group_settings SET require_approval=true WHERE conversation_id=$1", group); err != nil {
		t.Fatal(err)
	}
	if err = tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case w := <-result:
		var body struct {
			Status string `json:"status"`
		}
		if err = json.Unmarshal(w.Body.Bytes(), &body); err != nil || w.Code != 200 || body.Status != "pending" {
			t.Fatalf("join after approval change status=%d result=%s", w.Code, body.Status)
		}
	case <-ctx.Done():
		t.Fatal("join timed out")
	}
	f.count(t, 0, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, f.users[3])
	f.count(t, 1, "SELECT count(*) FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND status='pending'", group, f.users[3])
	f.count(t, 1, "SELECT use_count FROM group_invite_links WHERE id=$1", link.ID)
	checkEvents(false)
}
