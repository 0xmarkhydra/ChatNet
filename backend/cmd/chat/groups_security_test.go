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
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// Exercise real PostgreSQL roles and Redis-backed event handling with three
// distinct JWT identities. No mock authorization or in-memory group storage.
func TestGroupRolesThreeAccountsIntegration(t *testing.T) {
	dbURL, redisAddress := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddress == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR to verify real group permissions")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddress})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}

	secret := "group-permission-test-secret"
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	prefix := fmt.Sprintf("group_permission_%d", time.Now().UnixNano())
	for i := range ids {
		username := fmt.Sprintf("%s_%d", prefix, i)
		err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
           VALUES($1,$2,'!',$2) RETURNING id`, username+"@example.invalid", username).Scan(&ids[i])
		if err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), `DELETE FROM users WHERE id=$1`, ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], username, username)
		if err != nil {
			t.Fatal(err)
		}
	}
	firstBucket := time.Now().Unix() / 3600
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:community:create:%d:%d", bucket, ids[1]))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("group roles fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("group roles fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("group roles fixture keys remain", err)
		}
	}()
	defer cleanupFixtureCallRevocations(t, db, ids)
	var groupID int64
	err = db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','Permission test',$1) RETURNING id`, ids[0]).Scan(&groupID)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), `DELETE FROM conversations WHERE id=$1`, groupID)
	for i, role := range []string{"owner", "admin", "member"} {
		if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)`, groupID, ids[i], role); err != nil {
			t.Fatal(err)
		}
	}

	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	mw := func(fn http.HandlerFunc) http.Handler { return authx.Middleware(secret, fn) }
	mux.Handle("PATCH /api/conversations/{id}", mw(s.updateGroup))
	mux.Handle("POST /api/conversations/groups", mw(s.createGroup))
	mux.Handle("GET /api/conversations/{id}/members", mw(s.listGroupMembers))
	mux.Handle("GET /api/conversations/memberships", mw(s.listConversationMemberships))
	mux.Handle("POST /api/conversations/{id}/members", mw(s.addGroupMembers))
	mux.Handle("PATCH /api/conversations/{id}/members/{userId}", mw(s.updateGroupMemberRole))
	mux.Handle("DELETE /api/conversations/{id}/members/{userId}", mw(s.removeGroupMember))
	base := fmt.Sprintf("/api/conversations/%d", groupID)
	memberPath := func(id int64) string { return fmt.Sprintf("%s/members/%d", base, id) }
	req := func(actor int, method, path, body string, want int) {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, r)
		if res.Code != want {
			t.Fatalf("actor %d %s %s: %d want %d: %s", actor, method, path, res.Code, want, res.Body.String())
		}
	}

	// A second conversation allows cursor/limit verification. Both endpoints
	// reveal only the authenticated actor's memberships.
	var otherID int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by)
		VALUES('group','Membership cursor test',$1) RETURNING id`, ids[0]).Scan(&otherID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", otherID)
	if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role)
		VALUES($1,$2,'owner')`, otherID, ids[0]); err != nil {
		t.Fatal(err)
	}
	type membershipPage struct {
		IDs       []int64 `json:"ids"`
		NextAfter *int64  `json:"nextAfter"`
	}
	snapshot := func(actor int, suffix string) membershipPage {
		t.Helper()
		req := httptest.NewRequest(http.MethodGet, "/api/conversations/memberships"+suffix, nil)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != 200 {
			t.Fatalf("memberships actor %d: %d %s", actor, rec.Code, rec.Body.String())
		}
		var page membershipPage
		if err := json.Unmarshal(rec.Body.Bytes(), &page); err != nil {
			t.Fatal(err)
		}
		return page
	}
	noAuth := httptest.NewRecorder()
	mux.ServeHTTP(noAuth, httptest.NewRequest(http.MethodGet, "/api/conversations/memberships", nil))
	if noAuth.Code != http.StatusUnauthorized {
		t.Fatalf("membership snapshot must require authentication, got %d", noAuth.Code)
	}
	pageOne := snapshot(0, "?limit=1")
	if len(pageOne.IDs) != 1 || pageOne.IDs[0] != groupID || pageOne.NextAfter == nil ||
		*pageOne.NextAfter != groupID {
		t.Fatalf("invalid first membership page: %+v", pageOne)
	}
	pageTwo := snapshot(0, fmt.Sprintf("?limit=1&after=%d", *pageOne.NextAfter))
	if len(pageTwo.IDs) != 1 || pageTwo.IDs[0] != otherID || pageTwo.NextAfter != nil {
		t.Fatalf("invalid second membership page: %+v", pageTwo)
	}
	if page := snapshot(2, ""); len(page.IDs) != 1 || page.IDs[0] != groupID {
		t.Fatalf("account 2 must see only its own group: %+v", page)
	}
	req(2, "GET", "/api/conversations/memberships?limit=501", "", 400)
	req(2, "GET", "/api/conversations/memberships?after=-1", "", 400)
	req(2, "GET", base+"/members", "", 200)
	req(2, "PATCH", base, `{"name":"forbidden"}`, 403)
	req(2, "POST", base+"/members", `{"usernames":["nonexistent"]}`, 403)
	req(2, "PATCH", memberPath(ids[1]), `{"role":"owner"}`, 403)
	req(2, "DELETE", memberPath(ids[1]), "", 403)
	// A failed rename must not alter the group, its roster, audit history or
	// connected clients. Reuse the existing role fixture rather than new users.
	func() {
		subs := make([]*redis.PubSub, len(ids))
		for i, id := range ids {
			subs[i] = rdb.Subscribe(ctx, userChannel(id))
			defer subs[i].Close()
			if _, err := subs[i].Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		events := func(want int) {
			t.Helper()
			for i, sub := range subs {
				marker := fmt.Sprintf("rename-fixture-%d-%d-%d", groupID, i, time.Now().UnixNano())
				deadline, done := context.WithTimeout(ctx, 3*time.Second)
				if err := rdb.Publish(deadline, userChannel(ids[i]), marker).Err(); err != nil {
					done()
					t.Fatal(err)
				}
				n := 0
				for {
					msg, err := sub.ReceiveMessage(deadline)
					if err != nil {
						done()
						t.Fatal(err)
					}
					if msg.Payload == marker {
						break
					}
					var e realtimeEvent
					if json.Unmarshal([]byte(msg.Payload), &e) != nil || e.Type != "conversation.updated" || e.ConversationID != groupID {
						done()
						t.Fatal("unexpected rename event")
					}
					n++
				}
				done()
				if n != want {
					t.Fatalf("actor %d rename events %d want %d", i, n, want)
				}
			}
		}
		state := func() string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
   'groups',(SELECT jsonb_agg(to_jsonb(c) ORDER BY id) FROM conversations c WHERE id=ANY($1::bigint[])),
   'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY conversation_id,user_id) FROM conversation_members m WHERE conversation_id=ANY($1::bigint[])),
   'audit',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM group_admin_audit a WHERE conversation_id=ANY($1::bigint[])))::text`, []int64{groupID, otherID}).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		exec := func(q string, args ...any) {
			t.Helper()
			if _, err := db.Exec(ctx, q, args...); err != nil {
				t.Fatal(err)
			}
		}
		before := state()
		func() {
			exec(`CREATE FUNCTION fixture_group_rename_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture rename audit failure'; END $$`)
			defer exec("DROP FUNCTION fixture_group_rename_fault()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER fixture_group_rename_fault AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='group.renamed') EXECUTE FUNCTION fixture_group_rename_fault()", groupID))
			defer exec("DROP TRIGGER fixture_group_rename_fault ON group_admin_audit")
			req(1, "PATCH", base, `{"name":"Admin rename"}`, 500)
			if state() != before {
				t.Fatal("rename commit failure changed group or audit")
			}
			events(0)
		}()
		req(1, "PATCH", base, `{"name":"Admin rename"}`, 200)
		var name, otherName string
		var count int
		if err := db.QueryRow(ctx, `SELECT (SELECT name FROM conversations WHERE id=$1),(SELECT name FROM conversations WHERE id=$2),(SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='group.renamed' AND actor_id=$3 AND details->>'before'='Permission test' AND details->>'after'='Admin rename')`, groupID, otherID, ids[1]).Scan(&name, &otherName, &count); err != nil || name != "Admin rename" || otherName != "Membership cursor test" || count != 1 {
			t.Fatal("rename changed wrong group or missing exact audit", err)
		}
		events(1)
	}()
	req(0, "DELETE", memberPath(ids[0]), "", 409)
	req(1, "PATCH", memberPath(ids[2]), `{"role":"admin"}`, 403)
	req(0, "PATCH", memberPath(ids[1]), `{"role":"owner"}`, 200)
	req(0, "PATCH", memberPath(ids[2]), `{"role":"admin"}`, 403)
	req(1, "PATCH", memberPath(ids[2]), `{"role":"admin"}`, 200)
	req(0, "DELETE", memberPath(ids[2]), "", 403)
	// Subscribe before the kick, as a connected browser would.
	removedEvents := rdb.Subscribe(ctx, userChannel(ids[2]))
	defer removedEvents.Close()
	if _, err := removedEvents.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	req(1, "DELETE", memberPath(ids[2]), "", 200)
	select {
	case message := <-removedEvents.Channel():
		if message == nil {
			t.Fatal("kicked member event subscription closed")
		}
		var event realtimeEvent
		if err := json.Unmarshal([]byte(message.Payload), &event); err != nil {
			t.Fatal(err)
		}
		if event.Type != "conversation.removed" || event.ConversationID != groupID {
			t.Fatalf("expected conversation.removed for group %d, got %+v", groupID, event)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("kicked member did not receive realtime removal event")
	}
	req(2, "GET", base+"/members", "", 403)
	if page := snapshot(2, ""); len(page.IDs) != 0 || page.NextAfter != nil {
		t.Fatalf("kicked account retained membership snapshot: %+v", page)
	}
	req(2, "PATCH", base, `{"name":"kicked"}`, 403)
	// Direct addition and group creation must reject non-friends, even when
	// a caller bypasses the friend-only picker and submits a username directly.
	req(1, "POST", base+"/members", fmt.Sprintf(`{"usernames":["%s_2"]}`, prefix), 403)
	req(1, "POST", "/api/conversations/groups", fmt.Sprintf(`{"name":"Not friends","usernames":["%s_2"]}`, prefix), 403)

	low, high := ids[1], ids[2]
	if low > high {
		low, high = high, low
	}
	if _, err := db.Exec(ctx, `
		INSERT INTO friend_connections(user_low,user_high,requested_by,status)
		VALUES($1,$2,$3,'pending')
	`, low, high, ids[1]); err != nil {
		t.Fatal(err)
	}
	// Pending invitations and blocked users are not eligible for direct addition.
	req(1, "POST", base+"/members", fmt.Sprintf(`{"usernames":["%s_2"]}`, prefix), 403)
	if _, err := db.Exec(ctx, `UPDATE friend_connections SET status='accepted' WHERE user_low=$1 AND user_high=$2`, low, high); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[2], ids[1]); err != nil {
		t.Fatal(err)
	}
	req(1, "POST", base+"/members", fmt.Sprintf(`{"usernames":["%s_2"]}`, prefix), 403)
	if _, err := db.Exec(ctx, `DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, ids[2], ids[1]); err != nil {
		t.Fatal(err)
	}
	// A later re-invitation by a friend must appear in the snapshot.
	req(1, "POST", base+"/members", fmt.Sprintf(`{"usernames":["%s_2"]}`, prefix), 200)
	if page := snapshot(2, ""); len(page.IDs) != 1 || page.IDs[0] != groupID {
		t.Fatalf("re-invited user missing from membership snapshot: %+v", page)
	}
	req(1, "DELETE", memberPath(ids[2]), "", 200)
	req(0, "DELETE", memberPath(ids[0]), "", 200)
	req(0, "GET", base+"/members", "", 403)
	req(1, "DELETE", memberPath(ids[1]), "", 409)

	var owners int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND role='owner'`, groupID).Scan(&owners); err != nil {
		t.Fatal(err)
	}
	if owners != 1 {
		t.Fatalf("wanted exactly one owner, found %d", owners)
	}
}
