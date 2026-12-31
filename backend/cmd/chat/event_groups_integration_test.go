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

func TestEventGroupJoinIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for i := 0; i < 2; i++ {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const secret = "event-management-fixture"
	var ids [4]int64
	var tokens [4]string
	var sessionKeys []string
	startBucket := time.Now().Unix() / 60
	defer func() {
		for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, uid := range ids {
				if uid == 0 {
					continue
				}
				for _, scope := range []string{"community:join"} {
					sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:rate:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		clean, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if len(sessionKeys) > 0 {
			if err := rdb.Del(clean, sessionKeys...).Err(); err != nil {
				t.Error(err)
			}
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("ev_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name, ids[i], sid)
		sessionKeys = append(sessionKeys,
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid))
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	var group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Fixture',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", group, ids[0])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	mux.Handle("POST /api/group-invites/event/{id}/join", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.joinEventGroup)))
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}

	var event int64
	if err = db.QueryRow(ctx, "INSERT INTO social_events(creator_id,title,starts_at,conversation_id,visibility) VALUES($1,'Join fixture',NOW()+INTERVAL '1 day',$2,'private') RETURNING id", ids[0], group).Scan(&event); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM social_events WHERE id=$1", event)
	exec("INSERT INTO event_invitees(event_id,user_id) VALUES($1,$2),($1,$3)", event, ids[1], ids[2])
	path := fmt.Sprintf("/api/group-invites/event/%d/join", event)
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
	withEvents := func(recipients []int, attempt func()) {
		t.Helper()
		sub := rdb.Subscribe(ctx, channels...)
		defer sub.Close()
		for range channels {
			if _, err := sub.Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		attempt()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "event-group-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("event group marker", n, err)
		}
		expected := map[string]bool{}
		for _, i := range recipients {
			expected[channels[i]] = true
		}
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var v realtimeEvent
			if !expected[msg.Channel] || json.Unmarshal([]byte(msg.Payload), &v) != nil || v != (realtimeEvent{Type: "conversation.updated", ConversationID: group}) {
				t.Fatal("unexpected or duplicate event group notification")
			}
			delete(expected, msg.Channel)
		}
		if len(expected) != 0 {
			t.Fatal("missing member events")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'event',(SELECT to_jsonb(e) FROM social_events e WHERE id=$1),
 'rsvps',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY user_id),'[]') FROM social_event_rsvps r WHERE event_id=$1),
 'invitees',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY user_id),'[]') FROM event_invitees i WHERE event_id=$1),
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$2),
 'requests',(SELECT COALESCE(jsonb_agg(to_jsonb(j) ORDER BY user_id),'[]') FROM group_join_requests j WHERE conversation_id=$2),
 'settings',(SELECT to_jsonb(g) FROM group_settings g WHERE conversation_id=$2),
 'audit',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_admin_audit a WHERE conversation_id=$2))::text`, event, group).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(actor int, action string) {
		t.Helper()
		before := snapshot()
		name := fmt.Sprintf("fixture_event_join_commit_%d", group)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture event join commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.actor_id=%d AND NEW.action='%s') EXECUTE FUNCTION %s()", name, group, ids[actor], action, name))
		defer exec("DROP TRIGGER " + name + " ON group_admin_audit")
		withEvents(nil, func() { req(actor, "POST", path, "", 503) })
		if snapshot() != before {
			t.Fatal("failed event join changed durable rows", action)
		}
	}
	req(3, "POST", path, "", 404)
	req(1, "POST", path, "", 409)
	exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going'),($1,$3,'going')", event, ids[1], ids[2])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2])
	req(2, "POST", path, "", 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[2])
	// A cancellation holding the event row lock must win over a new attendee
	// join. Observe the real blocked SELECT rather than relying on a sleep.
	beforeCancel := snapshot()
	withEvents(nil, func() {
		cancelTx, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer cancelTx.Rollback(ctx)
		var holder int
		if err = cancelTx.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
			t.Fatal(err)
		}
		if _, err = cancelTx.Exec(ctx, "UPDATE social_events SET status='cancelled',cancelled_at=NOW() WHERE id=$1", event); err != nil {
			t.Fatal(err)
		}
		results := make(chan *httptest.ResponseRecorder, 1)
		go func() {
			r := httptest.NewRequest("POST", path, nil).WithContext(ctx)
			r.Header.Set("Authorization", "Bearer "+tokens[1])
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, r)
			results <- w
		}()
		wait, stop := context.WithTimeout(ctx, 5*time.Second)
		defer stop()
		for {
			select {
			case w := <-results:
				t.Fatalf("join did not wait for event cancellation: %d", w.Code)
			default:
			}
			var blocked bool
			if err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE $1::int=ANY(pg_blocking_pids(pid)) AND query LIKE '%FOR SHARE OF e%')`, holder).Scan(&blocked); err != nil {
				t.Fatal(err)
			}
			if blocked {
				break
			}
			select {
			case <-wait.Done():
				t.Fatal("join did not reach cancellation lock")
			case <-time.After(5 * time.Millisecond):
			}
		}
		if err = cancelTx.Commit(ctx); err != nil {
			t.Fatal(err)
		}
		select {
		case w := <-results:
			if w.Code != 409 {
				t.Fatalf("cancelled event join got %d", w.Code)
			}
		case <-ctx.Done():
			t.Fatal("cancelled event join timed out")
		}
		req(1, "POST", path, "", 409)
	})
	exec("UPDATE social_events SET status='scheduled',cancelled_at=NULL WHERE id=$1", event)
	if snapshot() != beforeCancel {
		t.Fatal("cancellation race changed membership, RSVP, invitees or audit")
	}
	failCommit(1, "member.joined")
	withEvents([]int{0, 1}, func() { req(1, "POST", path, "", 200) })
	withEvents(nil, func() { req(1, "POST", path, "", 200) })
	withEvents([]int{0, 1, 2}, func() {
		results := make(chan int, 2)
		for i := 0; i < 2; i++ {
			go func() {
				r := httptest.NewRequest("POST", path, nil).WithContext(ctx)
				r.Header.Set("Authorization", "Bearer "+tokens[2])
				w := httptest.NewRecorder()
				mux.ServeHTTP(w, r)
				results <- w.Code
			}()
		}
		for i := 0; i < 2; i++ {
			if got := <-results; got != 200 {
				t.Fatalf("concurrent join: %d", got)
			}
		}
	})
	var n int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='member.joined'", group).Scan(&n); err != nil || n != 2 {
		t.Fatal(n, err)
	}
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	exec("INSERT INTO group_admin_audit(conversation_id,actor_id,target_user_id,action) VALUES($1,$2,$3,'member.removed')", group, ids[0], ids[1])
	req(1, "POST", path, "", 403)
	exec("UPDATE social_event_rsvps SET status='declined' WHERE event_id=$1 AND user_id=$2", event, ids[2])
	exec("UPDATE social_events SET status='cancelled',cancelled_at=NOW() WHERE id=$1", event)
	req(2, "POST", path, "", 409)
	exec("UPDATE social_events SET status='scheduled',cancelled_at=NULL WHERE id=$1", event)
	// Declining or cancelling the event leaves the membership alone.
	if err = db.QueryRow(ctx, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[2]).Scan(&n); err != nil || n != 1 {
		t.Fatal(n, err)
	}
	// A group that needs approval gets one pending request, not a member.
	exec("INSERT INTO group_settings(conversation_id,require_approval) VALUES($1,TRUE) ON CONFLICT(conversation_id) DO UPDATE SET require_approval=TRUE", group)
	exec("INSERT INTO event_invitees(event_id,user_id) VALUES($1,$2)", event, ids[3])
	exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going')", event, ids[3])
	failCommit(3, "join.requested")
	withEvents(nil, func() {
		for range 2 {
			if got := string(req(3, "POST", path, "", 200)); !strings.Contains(got, `"status":"pending"`) {
				t.Fatal("approval skipped", got)
			}
		}
	})
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2)*10
 +(SELECT count(*) FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND status='pending')`, group, ids[3]).Scan(&n); err != nil || n != 1 {
		t.Fatal(n, err)
	}
	// A creator who does not manage the group cannot open it to outsiders.
	exec("UPDATE group_settings SET require_approval=FALSE WHERE conversation_id=$1", group)
	exec("DELETE FROM group_join_requests WHERE conversation_id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", group, ids[1])
	var old int64
	if err = db.QueryRow(ctx, "INSERT INTO social_events(creator_id,title,starts_at,conversation_id) VALUES($1,'Linked by a member',NOW()+INTERVAL '1 day',$2) RETURNING id", ids[1], group).Scan(&old); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going'),($1,$3,'going')", old, ids[2], ids[3])
	oldPath := fmt.Sprintf("/api/group-invites/event/%d/join", old)
	refused := func(state string) {
		t.Helper()
		for _, approval := range []bool{false, true} {
			exec("UPDATE group_settings SET require_approval=$2 WHERE conversation_id=$1", group, approval)
			req(3, "POST", oldPath, "", 409)
		}
		exec("UPDATE group_settings SET require_approval=FALSE WHERE conversation_id=$1", group)
		if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2)
 +(SELECT count(*) FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2)`, group, ids[3]).Scan(&n); err != nil || n != 0 {
			t.Fatal(state, n, err)
		}
		req(2, "POST", oldPath, "", 200) // Already a member.
	}
	refused("linked by a plain member")
	exec("UPDATE conversation_members SET role='admin' WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	exec("UPDATE conversation_members SET role='member' WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	refused("creator demoted")
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	refused("creator left")
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'admin')", group, ids[1])
	req(3, "POST", oldPath, "", 200)
	// Without its group the event has nothing to join.
	exec("DELETE FROM conversations WHERE id=$1", group)
	req(3, "POST", path, "", 409)
}
