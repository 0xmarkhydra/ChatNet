package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"
	"time"

	contactsdomain "chatnet/cmd/chat/internal/contacts"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestFriendRequestsIntegration(t *testing.T) {
	dbURL, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddr == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR for integration tests")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	const secret = "friend-request-recovery-fixture"
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("friend_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		defer rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid))
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	events := func(changed bool) {
		t.Helper()
		expected := map[string]bool{}
		if changed {
			expected[channels[0]], expected[channels[1]] = true, true
		}
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "friend-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("marker", n, err)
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
			if !expected[msg.Channel] || json.Unmarshal([]byte(msg.Payload), &event) != nil || event != (realtimeEvent{Type: "friend.updated"}) {
				t.Fatal("unexpected or duplicated friend event")
			}
			delete(expected, msg.Channel)
		}
		if len(expected) != 0 {
			t.Fatal("missing friend events", len(expected))
		}
	}
	eventBoth := func() { t.Helper(); events(true) }
	request := func(actor int, endpoint http.HandlerFunc, method, query string, want int) contactsdomain.FriendConnection {
		t.Helper()
		r := httptest.NewRequest(method, "/api/friends/test"+query, nil)
		r.SetPathValue("id", fmt.Sprint(ids[1-actor]))
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		authx.CachedSessionMiddleware(secret, db, rdb, endpoint).ServeHTTP(w, r.WithContext(ctx))
		if w.Code != want {
			t.Fatalf("%s %s: got %d %s, want %d", method, query, w.Code, w.Body.String(), want)
		}
		var item contactsdomain.FriendConnection
		_ = json.Unmarshal(w.Body.Bytes(), &item)
		return item
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'connections',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY user_low,user_high),'[]') FROM friend_connections c WHERE user_low=ANY($1) OR user_high=ANY($1)),
 'ledger',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM friend_request_events e WHERE sender_id=ANY($1) OR recipient_id=ANY($1)))::text`, ids).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	views := func() []string {
		t.Helper()
		var out []string
		for actor := range ids {
			for _, handler := range []http.HandlerFunc{s.listFriends, s.listFriendRequests} {
				r := httptest.NewRequest("GET", "/api/friends", nil).WithContext(ctx)
				r.Header.Set("Authorization", "Bearer "+tokens[actor])
				w := httptest.NewRecorder()
				authx.CachedSessionMiddleware(secret, db, rdb, handler).ServeHTTP(w, r)
				if w.Code != 200 {
					t.Fatal("friend list status", w.Code)
				}
				out = append(out, w.Body.String())
			}
		}
		return out
	}
	fault := func(table, change, predicate string, attempt func()) {
		t.Helper()
		before, priorViews := snapshot(), views()
		name := fmt.Sprintf("friend_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture friend commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		attempt()
		if snapshot() != before || !slices.Equal(views(), priorViews) {
			t.Fatal("failed friend operation changed durable rows or list projections")
		}
		events(false)
	}
	low, high := orderedUserPair(ids[0], ids[1])
	connNew := fmt.Sprintf("NEW.user_low=%d AND NEW.user_high=%d", low, high)
	connOld := fmt.Sprintf("OLD.user_low=%d AND OLD.user_high=%d", low, high)
	fault("friend_request_events", "INSERT", fmt.Sprintf("NEW.sender_id=%d AND NEW.recipient_id=%d", ids[0], ids[1]), func() {
		request(0, s.sendFriendRequest, "POST", "", 503)
	})
	request(0, s.removeFriendConnection, "DELETE", "?direction=bad", 400)
	if item := request(0, s.sendFriendRequest, "POST", "", 200); item.Direction != "outgoing" {
		t.Fatalf("sender direction: %+v", item)
	}
	eventBoth()
	request(0, s.removeFriendConnection, "DELETE", "?direction=accepted", 409)
	request(0, s.sendFriendRequest, "POST", "", 200)
	if item := request(1, s.sendFriendRequest, "POST", "", 200); item.Direction != "incoming" {
		t.Fatalf("crossed request lost direction: %+v", item)
	}
	request(0, s.acceptFriendRequest, "POST", "", 404)
	request(0, s.removeFriendConnection, "DELETE", "?direction=incoming", 409)
	events(false)
	fault("friend_connections", "UPDATE", connNew, func() {
		request(1, s.acceptFriendRequest, "POST", "", 500)
	})
	if item := request(1, s.acceptFriendRequest, "POST", "", 200); item.Status != "accepted" {
		t.Fatalf("accept: %+v", item)
	}
	eventBoth()
	request(0, s.removeFriendConnection, "DELETE", "?direction=outgoing", 409)
	if item := request(0, s.sendFriendRequest, "POST", "", 200); item.Status != "accepted" {
		t.Fatal("stale cancellation removed friendship")
	}
	events(false)
	fault("friend_connections", "DELETE", connOld, func() {
		request(0, s.removeFriendConnection, "DELETE", "?direction=accepted", 500)
	})
	request(0, s.removeFriendConnection, "DELETE", "?direction=accepted", 200)
	eventBoth()
	request(1, s.sendFriendRequest, "POST", "", 200)
	eventBoth()
	fault("friend_connections", "DELETE", connOld, func() {
		request(0, s.removeFriendConnection, "DELETE", "?direction=incoming", 500)
	})
	request(0, s.removeFriendConnection, "DELETE", "?direction=incoming", 200)
	eventBoth()
	request(0, s.sendFriendRequest, "POST", "", 200)
	eventBoth()
	fault("friend_connections", "DELETE", connOld, func() {
		request(0, s.removeFriendConnection, "DELETE", "?direction=outgoing", 500)
	})
	request(0, s.removeFriendConnection, "DELETE", "?direction=outgoing", 200)
	eventBoth()
	var left, right int
	if err := db.QueryRow(ctx, `SELECT count(*) FILTER(WHERE sender_id=$1 AND recipient_id=$2),count(*) FILTER(WHERE sender_id=$2 AND recipient_id=$1)
 FROM friend_request_events WHERE sender_id=ANY($3)`, ids[0], ids[1], ids).Scan(&left, &right); err != nil || left != 2 || right != 1 {
		t.Fatal("failed requests or cancellations changed rolling request ledger", left, right, err)
	}
	events(false)
	if _, err := s.friendConnectionFor(ctx, ids[0], ids[1]); err == nil {
		t.Fatal("cancel retained request")
	}
}
