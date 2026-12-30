package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strconv"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestLoadPinnedMessages(t *testing.T) {
	at := time.Now()
	pins := []pinRow{{id: 1, at: at, actorID: 9, actorUsername: "actor"}, {id: 2}, {id: 3}, {id: 4}}
	items, err := loadPinnedMessages(pins, func(id int64) (message, error) {
		switch id {
		case 2:
			return message{}, pgx.ErrNoRows
		case 3:
			return message{Deleted: true}, nil
		default:
			return message{ID: id}, nil
		}
	})
	if err != nil || len(items) != 2 || items[0].Message.ID != 1 || items[0].PinnedAt != at || items[0].PinnedByID != 9 || items[0].PinnedByUsername != "actor" || items[1].Message.ID != 4 {
		t.Fatalf("unexpected pins: %v, %v", items, err)
	}

	failure := errors.New("storage unavailable")
	items, err = loadPinnedMessages(pins, func(id int64) (message, error) {
		if id == 2 {
			return message{}, failure
		}
		return message{ID: id}, nil
	})
	if !errors.Is(err, failure) || items != nil {
		t.Fatalf("expected failure without partial results: %v, %v", items, err)
	}
}

func TestMessagePinPermissionMatrix(t *testing.T) {
	for _, tc := range []struct {
		typ  string
		want bool
	}{
		{"direct", true},
		{"group", true},
		{"unknown", false},
		{"", false},
	} {
		if got := canChangeMessagePin(tc.typ); got != tc.want {
			t.Errorf("type=%s got=%v want=%v", tc.typ, got, tc.want)
		}
	}
}

func TestChatPinsIntegration(t *testing.T) {
	dbURL, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddr == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR for integration")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := disposableChatDBConfig(dbURL)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, jwtSecret: "pins-integration-secret"}
	suffix := strconv.FormatInt(time.Now().UnixNano(), 10)
	userIDs := []int64{}
	users := []string{}
	for _, label := range []string{"a", "b", "c", "d"} {
		name := "pin" + label + suffix
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.com", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		userIDs = append(userIDs, id)
		users = append(users, name)
	}
	var directID, groupID, msgID int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,created_by) VALUES('direct',$1) RETURNING id`, userIDs[0]).Scan(&directID); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','Pins QA',$1) RETURNING id`, userIDs[0]).Scan(&groupID); err != nil {
		t.Fatal(err)
	}
	defer func() {
		_, _ = db.Exec(context.Background(), `DELETE FROM conversations WHERE id IN ($1,$2)`, directID, groupID)
		for _, id := range userIDs {
			_, _ = db.Exec(context.Background(), `DELETE FROM users WHERE id=$1`, id)
		}
	}()
	for _, id := range userIDs[:2] {
		if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)`, directID, id); err != nil {
			t.Fatal(err)
		}
	}
	for i, role := range []string{"owner", "admin", "member"} {
		if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)`, groupID, userIDs[i], role); err != nil {
			t.Fatal(err)
		}
	}
	if err := db.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text)
		VALUES($1,$2,'Shared pin') RETURNING id`, groupID, userIDs[2]).Scan(&msgID); err != nil {
		t.Fatal(err)
	}

	mux := http.NewServeMux()
	for _, route := range []struct {
		pattern string
		fn      http.HandlerFunc
	}{
		{"PUT /api/conversations/{id}/pin", s.setConversationPin},
		{"DELETE /api/conversations/{id}/pin", s.setConversationPin},
		{"GET /api/conversations", s.listConversations},
		{"PUT /api/messages/{id}/pin", s.setMessagePin},
		{"DELETE /api/messages/{id}/pin", s.setMessagePin},
		{"GET /api/conversations/{id}/pins", s.listPinnedMessages},
		{"DELETE /api/messages/{id}", s.deleteMessage},
	} {
		mux.Handle(route.pattern, authx.Middleware(s.jwtSecret, route.fn))
	}
	tokens := make([]string, len(users))
	for i := range users {
		token, err := authx.Sign(s.jwtSecret, userIDs[i], users[i], users[i])
		if err != nil {
			t.Fatal(err)
		}
		tokens[i] = token
	}
	request := func(actor int, method, path string) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, nil).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		response := httptest.NewRecorder()
		mux.ServeHTTP(response, req)
		return response
	}
	assert := func(actor int, method, path string, want int) *httptest.ResponseRecorder {
		t.Helper()
		response := request(actor, method, path)
		if response.Code != want {
			t.Fatalf("%s %s actor %d: %d %s", method, path, actor, response.Code, response.Body.String())
		}
		return response
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	subs := make([]*redis.PubSub, len(userIDs))
	for i, id := range userIDs {
		subs[i] = rdb.Subscribe(ctx, userChannel(id))
		defer subs[i].Close()
		if _, e := subs[i].Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	checkEvents := func(kind string, room, message int64, recipients ...int) {
		t.Helper()
		for i, sub := range subs {
			marker := fmt.Sprintf("pin-fixture-%d-%d-%d", room, i, time.Now().UnixNano())
			deadline, done := context.WithTimeout(ctx, 3*time.Second)
			if n, e := rdb.Publish(deadline, userChannel(userIDs[i]), marker).Result(); e != nil || n != 1 {
				done()
				t.Fatalf("pin marker subscribers=%d: %v", n, e)
			}
			seen := 0
			for {
				msg, e := sub.ReceiveMessage(deadline)
				if e != nil {
					done()
					t.Fatal(e)
				}
				if msg.Payload == marker {
					break
				}
				var evt realtimeEvent
				if json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.Type != kind || evt.ConversationID != room || evt.MessageID != message || evt.Message != nil {
					done()
					t.Fatalf("unexpected pin event to actor %d", i)
				}
				seen++
			}
			done()
			n := 0
			if slices.Contains(recipients, i) {
				n = 1
			}
			if seen != n {
				t.Fatalf("pin events actor %d got %d want %d", i, seen, n)
			}
		}
	}
	personalSnapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'members',(SELECT jsonb_agg(to_jsonb(cm) ORDER BY cm.user_id) FROM conversation_members cm WHERE conversation_id=$1),
 'archives',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.user_id) FROM conversation_archives a WHERE conversation_id=$1))::text`, directID).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	personalView := func() []string {
		t.Helper()
		var view []string
		for i := 0; i < 2; i++ {
			view = append(view, assert(i, "GET", fmt.Sprintf("/api/conversations?id=%d", directID), 200).Body.String())
		}
		return view
	}
	sharedSnapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'pins',(SELECT jsonb_agg(to_jsonb(p) ORDER BY p.message_id) FROM message_pins p WHERE message_id=$1),
 'audit',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM group_admin_audit a WHERE conversation_id=$2))::text`, msgID, groupID).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	sharedView := func() []string {
		t.Helper()
		var view []string
		for i := 0; i < 3; i++ {
			view = append(view, assert(i, "GET", fmt.Sprintf("/api/conversations/%d/pins", groupID), 200).Body.String())
		}
		return view
	}
	fault := func(table, event, predicate string, actor int, method, path string, snapshot func() string, view func() []string) {
		t.Helper()
		before, beforeView := snapshot(), view()
		ident := fmt.Sprintf("pin_fixture_commit_%d", msgID)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture pin commit fault'; END $$")
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON "+table); e != nil {
				t.Error(e)
			}
		}()
		assert(actor, method, path, 500)
		if snapshot() != before || !slices.Equal(view(), beforeView) {
			t.Fatal("pin commit failure changed rows or member views")
		}
		checkEvents("", 0, 0)
	}
	// Pinning is coupled to unarchiving only the acting member.
	exec("INSERT INTO conversation_archives(conversation_id,user_id,archived_at) VALUES($1,$2,'2026-12-01T00:00:00Z'),($1,$3,'2026-12-02T00:00:00Z')", directID, userIDs[0], userIDs[1])
	personalPredicate := fmt.Sprintf("NEW.conversation_id=%d AND NEW.user_id=%d AND NEW.pinned_at IS DISTINCT FROM OLD.pinned_at", directID, userIDs[0])
	directPath := fmt.Sprintf("/api/conversations/%d/pin", directID)
	fault("conversation_members", "UPDATE", personalPredicate, 0, "PUT", directPath, personalSnapshot, personalView)
	assert(0, "PUT", directPath, 200)
	assert(3, "PUT", directPath, 403)
	checkEvents("conversation.updated", directID, 0, 0)
	var archives, peerArchive int
	if e := db.QueryRow(ctx, "SELECT count(*),count(*) FILTER(WHERE user_id=$2 AND archived_at='2026-12-02T00:00:00Z') FROM conversation_archives WHERE conversation_id=$1", directID, userIDs[1]).Scan(&archives, &peerArchive); e != nil || archives != 1 || peerArchive != 1 {
		t.Fatalf("pin did not preserve the peer archive: %d/%d %v", archives, peerArchive, e)
	}
	for actor, wantPin := range []bool{true, false} {
		response := assert(actor, "GET", fmt.Sprintf("/api/conversations?id=%d", directID), 200)
		var cs []conversation
		if err := json.Unmarshal(response.Body.Bytes(), &cs); err != nil || len(cs) != 1 ||
			(cs[0].PinnedAt != nil) != wantPin {
			t.Fatalf("per-user pinned conversations actor=%d: %s / %v", actor, response.Body.String(), err)
		}
	}
	fault("conversation_members", "UPDATE", personalPredicate, 0, "DELETE", directPath, personalSnapshot, personalView)
	assert(0, "DELETE", directPath, 200)
	checkEvents("conversation.updated", directID, 0, 0)
	var pinned int
	if e := db.QueryRow(ctx, "SELECT count(*) FILTER(WHERE pinned_at IS NOT NULL) FROM conversation_members WHERE conversation_id=$1", directID).Scan(&pinned); e != nil || pinned != 0 {
		t.Fatalf("unpin did not clear personal pin: %d %v", pinned, e)
	}
	if e := db.QueryRow(ctx, "SELECT count(*),count(*) FILTER(WHERE user_id=$2 AND archived_at='2026-12-02T00:00:00Z') FROM conversation_archives WHERE conversation_id=$1", directID, userIDs[1]).Scan(&archives, &peerArchive); e != nil || archives != 1 || peerArchive != 1 {
		t.Fatalf("unpin changed archive: %d/%d %v", archives, peerArchive, e)
	}

	msgPath := fmt.Sprintf("/api/messages/%d/pin", msgID)
	pinsPath := fmt.Sprintf("/api/conversations/%d/pins", groupID)
	pinPredicate := func(action string) string {
		return fmt.Sprintf("NEW.conversation_id=%d AND NEW.action='%s' AND NEW.details->>'messageId'='%d'", groupID, action, msgID)
	}
	fault("group_admin_audit", "INSERT", pinPredicate("message.pinned"), 2, "PUT", msgPath, sharedSnapshot, sharedView)
	assert(2, "PUT", msgPath, 200) // ordinary group member can pin
	assert(3, "PUT", msgPath, 403) // non-member still forbidden
	checkEvents("pins.updated", groupID, msgID, 0, 1, 2)
	pinnedState := sharedSnapshot()
	assert(0, "PUT", msgPath, 200) // owner re-pinning is idempotent
	checkEvents("", 0, 0)
	if sharedSnapshot() != pinnedState {
		t.Fatal("duplicate pin changed pin or audit metadata")
	}
	var auditCount int
	if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM group_admin_audit
		WHERE conversation_id=$1 AND action='message.pinned'`, groupID).Scan(&auditCount); err != nil || auditCount != 1 {
		t.Fatalf("duplicate pin produced duplicate audit: count=%d err=%v", auditCount, err)
	}
	response := assert(2, "GET", pinsPath, 200)
	var pins []pinnedMessage
	if err := json.Unmarshal(response.Body.Bytes(), &pins); err != nil || len(pins) != 1 ||
		pins[0].Message.ID != msgID || pins[0].Message.Text != "Shared pin" ||
		pins[0].PinnedByID != userIDs[2] || pins[0].PinnedByUsername != users[2] {
		t.Fatalf("group member cannot see pin: %s / %v", response.Body.String(), err)
	}
	assert(3, "GET", pinsPath, 403)
	fault("group_admin_audit", "INSERT", pinPredicate("message.unpinned"), 2, "DELETE", msgPath, sharedSnapshot, sharedView)
	assert(2, "DELETE", msgPath, 200) // ordinary group member can unpin
	checkEvents("pins.updated", groupID, msgID, 0, 1, 2)
	unpinnedState := sharedSnapshot()
	assert(1, "DELETE", msgPath, 200) // admin unpinning is idempotent
	checkEvents("", 0, 0)
	if sharedSnapshot() != unpinnedState {
		t.Fatal("duplicate unpin changed audit metadata")
	}
	if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM group_admin_audit
		WHERE conversation_id=$1 AND action='message.unpinned'`, groupID).Scan(&auditCount); err != nil || auditCount != 1 {
		t.Fatalf("missing group unpin audit: count=%d err=%v", auditCount, err)
	}
	response = assert(2, "GET", pinsPath, 200)
	if response.Body.String() != "[]\n" {
		t.Fatalf("unpin did not remove pin: %s", response.Body.String())
	}
	assert(1, "PUT", msgPath, 200)
	checkEvents("pins.updated", groupID, msgID, 0, 1, 2)

	// Privacy: a message from someone who blocked the viewer must not appear in pins.
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, userIDs[2], userIDs[0]); err != nil {
		t.Fatal(err)
	}
	response = assert(0, "GET", pinsPath, 200)
	if response.Body.String() != "[]\n" {
		t.Fatalf("blocked sender's pin exposed: %s", response.Body.String())
	}
	assert(0, "PUT", msgPath, 403)
	if _, err := db.Exec(ctx, `DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, userIDs[2], userIDs[0]); err != nil {
		t.Fatal(err)
	}

	assert(2, "DELETE", fmt.Sprintf("/api/messages/%d", msgID), 200)
	var remaining int
	if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM message_pins WHERE message_id=$1`, msgID).Scan(&remaining); err != nil || remaining != 0 {
		t.Fatalf("recall did not clear pin: remaining=%d err=%v", remaining, err)
	}
	response = assert(2, "GET", pinsPath, 200)
	if response.Body.String() != "[]\n" {
		t.Fatalf("recalled message exposed: %s", response.Body.String())
	}
	assert(0, "PUT", msgPath, 409)
	if _, err := db.Exec(ctx, `DELETE FROM conversation_members
		WHERE conversation_id=$1 AND user_id=$2`, groupID, userIDs[1]); err != nil {
		t.Fatal(err)
	}
	assert(1, "GET", pinsPath, 403)
	assert(1, "DELETE", msgPath, 403)
}
