package main

import (
	"bytes"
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

func TestTravelCommunityGroupIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	const secret = "travel-group-test"
	for i := range ids {
		name := fmt.Sprintf("group_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	srv := &server{db: db}
	// Keep the existing PostgreSQL-only fixture usable; the full integration
	// run also supplies Redis to verify actual recipient events.
	if addr := os.Getenv("CHATNET_TEST_REDIS_ADDR"); addr != "" {
		srv.redis = redis.NewClient(&redis.Options{Addr: addr})
		defer srv.redis.Close()
		if err := srv.redis.Ping(ctx).Err(); err != nil {
			t.Fatal(err)
		}
		// Keep the real create/join limits during all scenario requests,
		// including the PostgreSQL-only publisher fallback below.
		rdb := srv.redis
		start := time.Now().Unix()
		keys := func(end int64) []string {
			var result []string
			for scope, window := range map[string]int64{"create": 3600, "join": 60} {
				for bucket := start / window; bucket <= end/window; bucket++ {
					for _, uid := range ids {
						result = append(result, fmt.Sprintf("chatnet:rate:community:%s:%d:%d", scope, bucket, uid))
					}
				}
			}
			return result
		}
		if n, e := rdb.Exists(ctx, keys(start)...).Result(); e != nil || n != 0 {
			t.Fatal("community fixture rate keys occupied", e)
		}
		defer func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			owned := keys(time.Now().Unix())
			if err := rdb.Del(cleanup, owned...).Err(); err != nil {
				t.Error(err)
				return
			}
			if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
				t.Error("community fixture rate keys remain", err)
			}
		}()
	} else {
		t.Log("community realtime assertions NOT RUN: isolated Redis unavailable")
	}
	observations := 0
	withEvents := func(id int64, members bool, action func()) {
		t.Helper()
		if srv.redis == nil {
			action()
			return
		}
		channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2])}
		sub := srv.redis.Subscribe(ctx, channels...)
		defer sub.Close()
		for range channels {
			if _, err := sub.Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		action()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "community-fixture-" + uuid.NewString()
		if n, err := srv.redis.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("community marker", n, err)
		}
		expected := map[string]bool{}
		if members {
			expected[channels[0]], expected[channels[1]] = true, true
		}
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var event realtimeEvent
			if !expected[msg.Channel] || json.Unmarshal([]byte(msg.Payload), &event) != nil || event != (realtimeEvent{Type: "conversation.updated", ConversationID: id}) {
				t.Fatal("unexpected or duplicate community event")
			}
			delete(expected, msg.Channel)
		}
		if len(expected) != 0 {
			t.Fatal("missing community member events")
		}
		observations += len(channels)
	}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/conversations/groups", srv.createGroup)
	mux.HandleFunc("GET /api/groups/public", srv.listPublicCommunities)
	mux.HandleFunc("POST /api/groups/{id}/join", srv.joinPublicCommunity)
	mux.HandleFunc("PATCH /api/conversations/{id}/group-settings", srv.patchGroupSettings)
	mux.HandleFunc("GET /api/conversations/{id}/community", srv.getCommunityProfile)
	mux.HandleFunc("PATCH /api/conversations/{id}/community", srv.patchCommunityProfile)
	handler := authx.Middleware(secret, mux)
	request := func(actor int, method, path string, body any, status int) string {
		t.Helper()
		raw := ""
		if body != nil {
			b, e := json.Marshal(body)
			if e != nil {
				t.Fatal(e)
			}
			raw = string(b)
		}
		req := httptest.NewRequest(method, path, strings.NewReader(raw))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s actor %d: got %d want %d: %s", method, path, actor, rec.Code, status, rec.Body.String())
		}
		return rec.Body.String()
	}
	create := func(name, visibility, place string, status int) int64 {
		t.Helper()
		raw := request(0, "POST", "/api/conversations/groups", map[string]any{"name": name, "topic": "trekking", "visibility": visibility, "placeId": place}, status)
		if status != 201 {
			return 0
		}
		var v struct{ ID int64 }
		if json.Unmarshal([]byte(raw), &v) != nil || v.ID < 1 {
			t.Fatal("bad group", raw)
		}
		return v.ID
	}
	containsID := func(raw string, id int64) bool {
		t.Helper()
		var items []struct{ ID int64 }
		if e := json.Unmarshal([]byte(raw), &items); e != nil {
			t.Fatal(e)
		}
		for _, item := range items {
			if item.ID == id {
				return true
			}
		}
		return false
	}
	list := "/api/groups/public"
	join := func(id int64) string { return fmt.Sprintf("/api/groups/%d/join", id) }
	profile := func(id int64) string { return fmt.Sprintf("/api/conversations/%d/community", id) }
	snapshot := func(id int64) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'conversation',(SELECT to_jsonb(c) FROM conversations c WHERE id=$1),
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1),
 'requests',(SELECT COALESCE(jsonb_agg(to_jsonb(j) ORDER BY user_id),'[]') FROM group_join_requests j WHERE conversation_id=$1),
 'settings',(SELECT to_jsonb(g) FROM group_settings g WHERE conversation_id=$1),
 'audit',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_admin_audit a WHERE conversation_id=$1))::text`, id).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(id int64, action string, attempt func()) {
		t.Helper()
		before := snapshot(id)
		exec := func(q string) {
			t.Helper()
			if _, err := db.Exec(ctx, q); err != nil {
				t.Fatal(err)
			}
		}
		name := fmt.Sprintf("fixture_community_commit_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture community commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='%s') EXECUTE FUNCTION %s()", name, id, action, name))
		defer exec("DROP TRIGGER " + name + " ON group_admin_audit")
		withEvents(id, false, attempt)
		if snapshot(id) != before {
			t.Fatal("failed community operation changed durable rows", action)
		}
	}
	countAudit := func(id int64, action string, want int) {
		t.Helper()
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action=$2", id, action).Scan(&count); err != nil || count != want {
			t.Fatalf("audit %s=%d want%d err=%v", action, count, want, err)
		}
	}
	create("invalid", "public", "not-a-place", 400)
	// Preserve the PostgreSQL-only creation path even in the Redis-enabled
	// run: group creation must be durable when the optional publisher is absent.
	publisher := srv.redis
	srv.redis = nil
	private := create("Private trek", "private", "vn-01", 201)
	srv.redis = publisher
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", private)
	if raw := request(0, "GET", profile(private), nil, 200); !strings.Contains(raw, `"visibility":"private"`) {
		t.Fatal("private group creation without publisher was not durable")
	}
	request(2, "GET", profile(private), nil, 404)
	public := create("Public trek", "public", "vn-01", 201)
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", public)
	if raw := request(1, "GET", list+"?place=vn-01&q=trekking", nil, 200); !containsID(raw, public) || containsID(raw, private) {
		t.Fatal("wrong public projection", raw)
	}
	request(1, "POST", join(private), nil, 404)
	request(1, "GET", profile(public), nil, 404)
	beforePublic := request(1, "GET", list+"?place=vn-01&q=trekking", nil, 200)
	failCommit(public, "community.join.member", func() {
		request(1, "POST", join(public), nil, 500)
	})
	request(1, "GET", profile(public), nil, 404)
	if request(1, "GET", list+"?place=vn-01&q=trekking", nil, 200) != beforePublic {
		t.Fatal("failed join changed public group membership or count")
	}
	withEvents(public, true, func() {
		if raw := request(1, "POST", join(public), nil, 200); !strings.Contains(raw, `"status":"member"`) {
			t.Fatal("join", raw)
		}
	})
	if raw := request(1, "GET", profile(public), nil, 200); !strings.Contains(raw, `"placeId":"vn-01"`) {
		t.Fatal("place missing", raw)
	}
	withEvents(public, false, func() { request(1, "POST", join(public), nil, 200) })
	countAudit(public, "community.join.member", 1)
	if raw := request(1, "GET", list+"?place=vn-01", nil, 200); !strings.Contains(raw, `"membership":"member"`) {
		t.Fatal("membership missing", raw)
	}
	if raw := request(1, "GET", fmt.Sprintf("%s?before=%d", list, public), nil, 200); containsID(raw, public) {
		t.Fatal("cursor repeated", raw)
	}
	approval := create("Approval trek", "public", "vn-01", 201)
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", approval)
	settingsPath := fmt.Sprintf("/api/conversations/%d/group-settings", approval)
	request(0, "PATCH", settingsPath, map[string]any{"requireApproval": false}, 200)
	request(0, "PATCH", settingsPath, map[string]any{"requireApproval": true}, 200)
	beforeApproval := request(1, "GET", list+"?place=vn-01", nil, 200)
	failCommit(approval, "community.join.pending", func() {
		request(1, "POST", join(approval), nil, 500)
	})
	request(1, "GET", profile(approval), nil, 404)
	if request(1, "GET", list+"?place=vn-01", nil, 200) != beforeApproval {
		t.Fatal("failed approval request changed public group projection")
	}
	withEvents(approval, false, func() {
		if raw := request(1, "POST", join(approval), nil, 200); !strings.Contains(raw, `"status":"pending"`) {
			t.Fatal("approval not enforced", raw)
		}
	})
	request(1, "GET", profile(approval), nil, 404)
	withEvents(approval, false, func() { request(1, "POST", join(approval), nil, 200) })
	countAudit(approval, "community.join.pending", 1)
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2]); err != nil {
		t.Fatal(err)
	}
	if raw := request(2, "GET", list+"?place=vn-01", nil, 200); containsID(raw, public) || containsID(raw, approval) {
		t.Fatal("blocked groups leaked", raw)
	}
	request(2, "POST", join(public), nil, 403)
	change := map[string]any{"visibility": "private", "topic": "trekking"}
	beforeProfile := request(1, "GET", profile(public), nil, 200)
	beforePublic = request(1, "GET", list+"?place=vn-01", nil, 200)
	failCommit(public, "community.updated", func() {
		request(0, "PATCH", profile(public), change, 500)
	})
	if request(1, "GET", profile(public), nil, 200) != beforeProfile || request(1, "GET", list+"?place=vn-01", nil, 200) != beforePublic {
		t.Fatal("failed visibility edit changed group profile or discovery")
	}
	withEvents(public, true, func() { request(0, "PATCH", profile(public), change, 200) })
	countAudit(public, "community.updated", 1)
	if raw := request(0, "GET", profile(public), nil, 200); !strings.Contains(raw, `"placeId":"vn-01"`) {
		t.Fatal("place lost on patch", raw)
	}
	if raw := request(1, "GET", list+"?place=vn-01", nil, 200); containsID(raw, public) {
		t.Fatal("private group leaked", raw)
	}
	t.Run("join waiting on group lock respects committed private visibility", func(t *testing.T) {
		target := create("Visibility race trek", "public", "vn-01", 201)
		defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", target)
		var before map[string]json.RawMessage
		if err := json.Unmarshal([]byte(snapshot(target)), &before); err != nil {
			t.Fatal(err)
		}
		withEvents(target, false, func() {
			wait, stop := context.WithTimeout(ctx, 10*time.Second)
			defer stop()
			holder, err := db.Begin(wait)
			if err != nil {
				t.Fatal(err)
			}
			defer holder.Rollback(context.Background())
			var locked int64
			if err := holder.QueryRow(wait, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", target).Scan(&locked); err != nil || locked != target {
				t.Fatal("cannot hold group", err)
			}
			var pid int
			if err := holder.QueryRow(wait, "SELECT pg_backend_pid()").Scan(&pid); err != nil {
				t.Fatal(err)
			}
			result := make(chan *httptest.ResponseRecorder, 1)
			go func() {
				r := httptest.NewRequest("POST", join(target), nil).WithContext(wait)
				r.Header.Set("Authorization", "Bearer "+tokens[1])
				w := httptest.NewRecorder()
				handler.ServeHTTP(w, r)
				result <- w
			}()
			observed := false
			for wait.Err() == nil {
				err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity
					WHERE datname=current_database() AND $1::int=ANY(pg_blocking_pids(pid))
					AND wait_event_type='Lock' AND query LIKE '%FOR UPDATE OF c%')`, pid).Scan(&observed)
				if err != nil || observed {
					break
				}
				time.Sleep(5 * time.Millisecond)
			}
			if observed && err == nil {
				tag, e := holder.Exec(wait, "UPDATE conversations SET group_visibility='private' WHERE id=$1", target)
				if e != nil || tag.RowsAffected() != 1 {
					err = fmt.Errorf("cannot switch fixture visibility: %v", e)
				}
			}
			if observed && err == nil {
				err = holder.Commit(wait)
			} else {
				_ = holder.Rollback(context.Background())
			}
			var w *httptest.ResponseRecorder
			select {
			case w = <-result:
			case <-wait.Done():
				t.Fatal("waiting join did not complete")
			}
			if !observed || err != nil {
				t.Fatal("did not observe join waiting on group lock", err)
			}
			if w.Code != 404 {
				t.Fatal("stale public visibility admitted member", w.Code)
			}
		})
		var after map[string]json.RawMessage
		if err := json.Unmarshal([]byte(snapshot(target)), &after); err != nil {
			t.Fatal(err)
		}
		for _, key := range []string{"members", "requests", "settings", "audit"} {
			if !bytes.Equal(before[key], after[key]) {
				t.Fatal("denied join changed durable group state", key)
			}
		}
		request(1, "GET", profile(target), nil, 404)
		if containsID(request(1, "GET", list+"?place=vn-01", nil, 200), target) {
			t.Fatal("committed private group visible")
		}
		if _, err := db.Exec(ctx, "UPDATE conversations SET group_visibility='public' WHERE id=$1", target); err != nil {
			t.Fatal(err)
		}
		withEvents(target, true, func() {
			if raw := request(1, "POST", join(target), nil, 200); !strings.Contains(raw, `"status":"member"`) {
				t.Fatal("retry did not join public group")
			}
		})
		countAudit(target, "community.join.member", 1)
		request(1, "GET", profile(target), nil, 200)
	})
	if srv.redis != nil {
		if observations != 30 {
			t.Fatal("incomplete community recipient observations", observations)
		}
		t.Logf("community realtime assertions PASS: %d recipient observations", observations)
	}
}
