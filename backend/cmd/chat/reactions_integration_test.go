package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// Opt-in, local-only E2E. Does not modify existing QA users or conversations.
func TestMessageReactionsLocalIntegration(t *testing.T) {
	if os.Getenv("CHATNET_REACTIONS_LOCAL_TEST") != "1" {
		t.Skip("set CHATNET_REACTIONS_LOCAL_TEST=1 for local PostgreSQL+Valkey integration")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()
	cfg := requireDisposableChatDB(t, "CHATNET_TEST_DATABASE_URL")
	redisAddr := strings.TrimSpace(os.Getenv("CHATNET_TEST_REDIS_ADDR"))
	if redisAddr == "" {
		t.Fatal("CHATNET_TEST_REDIS_ADDR must explicitly identify the disposable Redis fixture")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, jwtSecret: "test-reactions-secret"}

	ids := make([]int64, 3)
	tokens := make([]string, 4)
	for i := range ids {
		name := fmt.Sprintf("reaction_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
      VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign(s.jwtSecret, ids[i], name, name, fmt.Sprintf("reaction-device-%d", i))
		if err != nil {
			t.Fatal(err)
		}
		if i == 0 {
			tokens[3], err = authx.Sign(s.jwtSecret, ids[i], name, name, "reaction-device-secondary")
			if err != nil {
				t.Fatal(err)
			}
		}
	}
	var conversationID, messageID int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','reaction tests',$1) RETURNING id`, ids[0]).Scan(&conversationID); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		cleanup, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if _, err := db.Exec(cleanup, `DELETE FROM conversations WHERE id=$1`, conversationID); err != nil {
			t.Errorf("cleanup conversation: %v", err)
		}
		for _, id := range ids {
			if _, err := db.Exec(cleanup, `DELETE FROM users WHERE id=$1`, id); err != nil {
				t.Errorf("cleanup user: %v", err)
			}
		}
	})
	for _, id := range ids[:2] {
		if _, err = db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')`, conversationID, id); err != nil {
			t.Fatal(err)
		}
	}
	if err := db.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'reactions test') RETURNING id`, conversationID, ids[0]).Scan(&messageID); err != nil {
		t.Fatal(err)
	}

	call := func(actor int, emoji string, want int) message {
		t.Helper()
		req := httptest.NewRequest(http.MethodPost, fmt.Sprintf("/api/messages/%d/reactions", messageID), strings.NewReader(fmt.Sprintf(`{"emoji":%q}`, emoji))).WithContext(ctx)
		req.SetPathValue("id", fmt.Sprint(messageID))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		result := httptest.NewRecorder()
		authx.Middleware(s.jwtSecret, http.HandlerFunc(s.toggleMessageReaction)).ServeHTTP(result, req)
		if result.Code != want {
			t.Fatalf("actor %d emoji %s: HTTP %d, expected %d, body=%s", actor, emoji, result.Code, want, result.Body.String())
		}
		var m message
		if want == http.StatusOK {
			if err := json.Unmarshal(result.Body.Bytes(), &m); err != nil {
				t.Fatal(err)
			}
		}
		return m
	}
	assert := func(actor int, emoji string, count int, mine bool) {
		t.Helper()
		var rows []struct {
			emoji string
			count int
			mine  bool
		}
		m, err := s.loadMessage(ctx, messageID, ids[actor])
		if err != nil {
			t.Fatal(err)
		}
		for _, r := range m.Reactions {
			rows = append(rows, struct {
				emoji string
				count int
				mine  bool
			}{r.Emoji, r.Count, r.Mine})
		}
		matched := false
		for _, reaction := range rows {
			if reaction.emoji == emoji && reaction.count == count && reaction.mine == mine {
				matched = true
			}
		}
		if !matched {
			t.Fatalf("viewer %d: %+v want %s x%d mine=%v", actor, rows, emoji, count, mine)
		}
	}

	call(0, "👍", 200)
	assert(0, "👍", 1, true)
	assert(1, "👍", 1, false)
	call(1, "👍", 200)
	assert(0, "👍", 2, true)
	listUsers := func(actor, want int, filter ...string) []reactionUser {
		t.Helper()
		requestURL := fmt.Sprintf("/api/messages/%d/reactions", messageID)
		if len(filter) > 0 {
			requestURL += "?emoji=" + url.QueryEscape(filter[0])
		}
		req := httptest.NewRequest(http.MethodGet, requestURL, nil).WithContext(ctx)
		req.SetPathValue("id", fmt.Sprint(messageID))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		response := httptest.NewRecorder()
		authx.Middleware(s.jwtSecret, http.HandlerFunc(s.listMessageReactionUsers)).ServeHTTP(response, req)
		if response.Code != want {
			t.Fatalf("reaction users actor %d: got HTTP %d, want %d (%s)", actor, response.Code, want, response.Body.String())
		}
		if want != http.StatusOK {
			return nil
		}
		var page struct {
			Items   []reactionUser `json:"items"`
			HasMore bool           `json:"hasMore"`
		}
		if err := json.Unmarshal(response.Body.Bytes(), &page); err != nil {
			t.Fatal(err)
		}
		return page.Items
	}
	users := listUsers(0, http.StatusOK)
	if len(users) != 2 || users[0].UserID != ids[1] || users[1].UserID != ids[0] {
		t.Fatalf("expected both reactors newest first: %+v", users)
	}
	listUsers(2, http.StatusForbidden)
	call(0, "❤️", 200)
	assert(0, "❤️", 1, true)
	filtered := listUsers(1, http.StatusOK, "❤️")
	if len(filtered) != 1 || filtered[0].UserID != ids[0] || filtered[0].Emoji != "❤️" {
		t.Fatalf("emoji filter did not return matching reactor: %+v", filtered)
	}
	m, err := s.loadMessage(ctx, messageID, ids[1])
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Reactions) != 2 {
		t.Fatalf("switch must preserve peer like, got %+v", m.Reactions)
	}
	call(0, "❤️", 200) // same reaction removes it
	assert(1, "👍", 1, true)
	call(0, "😂", 200)
	call(0, "😮", 200)
	call(0, "😢", 200)
	call(0, "😡", 200)
	assert(0, "😡", 1, true)
	call(0, "🦄", 200) // Emoji beyond the original quick reactions are supported.
	assert(0, "🦄", 1, true)
	call(0, "not-an-emoji", 400)
	call(2, "👍", 403)

	// Realtime updates must carry recipient-specific 'mine', not actor's flag.
	peerEvents := rdb.Subscribe(ctx, authx.UserChannel(ids[1]))
	defer peerEvents.Close()
	if _, err := peerEvents.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	call(0, "😢", 200)
	receivedCtx, stop := context.WithTimeout(ctx, 3*time.Second)
	defer stop()
	event, err := peerEvents.ReceiveMessage(receivedCtx)
	if err != nil {
		t.Fatal(err)
	}
	var payload realtimeEvent
	if err := json.Unmarshal([]byte(event.Payload), &payload); err != nil {
		t.Fatal(err)
	}
	if payload.Type != "message.updated" || payload.Message == nil {
		t.Fatalf("unexpected event: %+v", payload)
	}
	for _, reaction := range payload.Message.Reactions {
		if reaction.Emoji == "👍" && !reaction.Mine {
			t.Fatalf("recipient lost own reaction state: %+v", payload.Message.Reactions)
		}
		if reaction.Emoji == "😢" && reaction.Mine {
			t.Fatalf("recipient inherited sender reaction state: %+v", payload.Message.Reactions)
		}
	}

	// Check exact per-viewer state, not just flags on any reactions that
	// happen to be present in the event.
	sorted := func(rows []messageReaction) []messageReaction {
		out := append([]messageReaction(nil), rows...)
		slices.SortFunc(out, func(a, b messageReaction) int { return strings.Compare(a.Emoji, b.Emoji) })
		return out
	}
	expected := func(viewer int, ownerEmoji string) []messageReaction {
		rows := []messageReaction{{Emoji: "👍", Count: 1, Mine: viewer == 1}}
		if ownerEmoji != "" {
			rows = append(rows, messageReaction{Emoji: ownerEmoji, Count: 1, Mine: viewer == 0})
		}
		return sorted(rows)
	}
	if payload.Message.ID != messageID || !slices.Equal(sorted(payload.Message.Reactions), expected(1, "😢")) {
		t.Fatal("peer update missing or misattributed reaction")
	}
	subs := []*redis.PubSub{rdb.Subscribe(ctx, authx.UserChannel(ids[0])), peerEvents, rdb.Subscribe(ctx, authx.UserChannel(ids[2]))}
	for _, i := range []int{0, 2} {
		defer subs[i].Close()
		if _, e := subs[i].Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	checkEvents := func(ownerEmoji string, want int) {
		t.Helper()
		for i, sub := range subs {
			barrier := fmt.Sprintf("reaction-fixture-%d-%d-%d", messageID, i, time.Now().UnixNano())
			deadline, done := context.WithTimeout(ctx, 3*time.Second)
			if n, e := rdb.Publish(deadline, authx.UserChannel(ids[i]), barrier).Result(); e != nil || n != 1 {
				done()
				t.Fatalf("reaction marker subscribers=%d: %v", n, e)
			}
			seen := 0
			for {
				msg, e := sub.ReceiveMessage(deadline)
				if e != nil {
					done()
					t.Fatal(e)
				}
				if msg.Payload == barrier {
					break
				}
				var evt realtimeEvent
				if i == 2 || json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.Type != "message.updated" || evt.ConversationID != conversationID || evt.Message == nil || evt.Message.ID != messageID || !slices.Equal(sorted(evt.Message.Reactions), expected(i, ownerEmoji)) {
					done()
					t.Fatalf("unexpected reaction event for viewer %d", i)
				}
				seen++
			}
			done()
			n := want
			if i == 2 {
				n = 0
			}
			if seen != n {
				t.Fatalf("viewer %d reaction events %d want %d", i, seen, n)
			}
		}
	}
	snapshot := func() string {
		t.Helper()
		var rows string
		if e := db.QueryRow(ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY user_id,emoji),'[]'::jsonb)::text FROM message_reactions r WHERE message_id=$1", messageID).Scan(&rows); e != nil {
			t.Fatal(e)
		}
		return rows
	}
	peerRow := func() string {
		t.Helper()
		var row string
		if e := db.QueryRow(ctx, "SELECT to_jsonb(r)::text FROM message_reactions r WHERE message_id=$1 AND user_id=$2", messageID, ids[1]).Scan(&row); e != nil {
			t.Fatal(e)
		}
		return row
	}
	current := func(ownerEmoji string) {
		t.Helper()
		for _, i := range []int{0, 1} {
			got, e := s.loadMessage(ctx, messageID, ids[i])
			if e != nil || !slices.Equal(sorted(got.Reactions), expected(i, ownerEmoji)) {
				t.Fatalf("viewer %d wrong reaction state: %v", i, e)
			}
			users := listUsers(i, 200)
			want := map[int64]string{ids[1]: "👍"}
			if ownerEmoji != "" {
				want[ids[0]] = ownerEmoji
			}
			for _, user := range users {
				if emoji, ok := want[user.UserID]; !ok || emoji != user.Emoji {
					t.Fatal("reaction user list changed unexpectedly")
				}
				delete(want, user.UserID)
			}
			if len(want) != 0 {
				t.Fatal("reaction user list missing reactor")
			}
		}
		listUsers(2, 403)
	}
	fault := func(event, row string, actor int, emoji, ownerEmoji string) {
		t.Helper()
		before := snapshot()
		beforeUsers := listUsers(0, 200)
		ident := fmt.Sprintf("reaction_fixture_commit_%d", messageID)
		run := func(q string) {
			t.Helper()
			if _, e := db.Exec(ctx, q); e != nil {
				t.Fatal(e)
			}
		}
		run("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture reaction commit fault'; END $$")
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		run(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON message_reactions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.message_id=%d AND %s.user_id=%d) EXECUTE FUNCTION %s()", ident, event, row, messageID, row, ids[0], ident))
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON message_reactions"); e != nil {
				t.Error(e)
			}
		}()
		call(actor, emoji, 500)
		if snapshot() != before || !reflect.DeepEqual(listUsers(0, 200), beforeUsers) {
			t.Fatal("reaction commit failure changed rows or user list")
		}
		current(ownerEmoji)
		checkEvents(ownerEmoji, 0)
	}
	current("😢")
	checkEvents("😢", 0)
	originalPeer := peerRow()
	fault("INSERT", "NEW", 0, "❤️", "😢")
	changed := call(3, "❤️", 200) // Retry from the second device of the same user.
	if changed.ID != messageID || !slices.Equal(sorted(changed.Reactions), expected(0, "❤️")) {
		t.Fatal("switch retry returned the wrong reaction state")
	}
	current("❤️")
	checkEvents("❤️", 1)
	if peerRow() != originalPeer {
		t.Fatal("switch changed the peer reaction row")
	}
	fault("DELETE", "OLD", 3, "❤️", "❤️")
	removed := call(0, "❤️", 200) // Toggle again only after the failed transaction.
	if removed.ID != messageID || !slices.Equal(sorted(removed.Reactions), expected(0, "")) {
		t.Fatal("remove retry returned the wrong reaction state")
	}
	current("")
	checkEvents("", 1)
	if peerRow() != originalPeer {
		t.Fatal("remove changed the peer reaction row")
	}

	if _, err := db.Exec(ctx, `DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2`, conversationID, ids[1]); err != nil {
		t.Fatal(err)
	}
	call(1, "😡", 403)
	listUsers(1, http.StatusForbidden)
}

// Opt-in tests may migrate and delete synthetic records. Refuse the shared
// development database; chatnet_it is the disposable database created by CI.
func disposableChatDBConfig(dsn string) (*pgxpool.Config, error) {
	if strings.TrimSpace(dsn) == "" {
		return nil, fmt.Errorf("an explicit disposable database URL is required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, fmt.Errorf("invalid test database URL")
	}
	name := cfg.ConnConfig.Database
	if name != "chatnet_it" && !(strings.HasPrefix(name, "test_") && len(name) > len("test_")) {
		return nil, fmt.Errorf("database must be chatnet_it or test_*")
	}
	return cfg, nil
}

func requireDisposableChatDB(t *testing.T, key string) *pgxpool.Config {
	t.Helper()
	cfg, err := disposableChatDBConfig(os.Getenv(key))
	if err != nil {
		t.Fatalf("%s: %v", key, err)
	}
	return cfg
}

func TestDisposableChatDBConfig(t *testing.T) {
	for _, tc := range []struct {
		name, dsn string
		valid     bool
	}{
		{"isolated", "postgres://fixture@127.0.0.1/test_d?sslmode=disable", true},
		{"CI", "postgres://fixture@127.0.0.1/chatnet_it?sslmode=disable", true},
		{"keyword", "host=127.0.0.1 user=fixture dbname=test_d sslmode=disable", true},
		{"development", "postgres://fixture@127.0.0.1/chatnet", false},
		{"default", "postgres://fixture@127.0.0.1/postgres", false},
		{"emptyPrefix", "postgres://fixture@127.0.0.1/test_", false},
		{"unrelatedCI", "postgres://fixture@127.0.0.1/chatnet_it_backup", false},
		{"absent", "", false},
		{"invalid", "postgres://fixture:fixture-only-secret@%%/test_d", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg, err := disposableChatDBConfig(tc.dsn)
			if tc.valid != (err == nil && cfg != nil) {
				t.Fatalf("valid=%t, config present=%t, err=%v", tc.valid, cfg != nil, err)
			}
			if err != nil && strings.Contains(err.Error(), "fixture-only-secret") {
				t.Fatal("database URL leaked in error")
			}
		})
	}
}
