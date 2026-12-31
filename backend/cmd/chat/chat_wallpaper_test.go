package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
)

func TestWallpaperCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room, other := f.group(t, false), f.group(t, false)
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec("UPDATE conversation_members SET chat_wallpaper='rose' WHERE conversation_id=$1 AND user_id=$2", room, f.users[1])
	exec("UPDATE conversation_members SET chat_wallpaper='sand' WHERE conversation_id=$1 AND user_id=$2", other, f.users[0])
	const secret = "wallpaper-recovery-fixture"
	var tokens [4]string
	for i, actor := range []int{0, 0, 1, 3} {
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", sid, f.users[actor], sid)
		var err error
		tokens[i], err = authx.Sign(secret, f.users[actor], "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: f.db, redis: f.rdb}
	mux := http.NewServeMux()
	mux.Handle("PUT /api/conversations/{id}/wallpaper", authx.SessionMiddleware(secret, f.db, http.HandlerFunc(s.setChatWallpaper)))
	mux.Handle("GET /api/conversations", authx.SessionMiddleware(secret, f.db, http.HandlerFunc(s.listConversations)))
	call := func(device int, method, path, body string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(f.ctx)
		if device >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[device])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s device %d: status %d want %d", method, path, device, w.Code, status)
		}
		return w.Body.Bytes()
	}
	path := fmt.Sprintf("/api/conversations/%d/wallpaper", room)
	view := func(device int, id int64, want string) {
		t.Helper()
		var list []conversation
		raw := call(device, "GET", fmt.Sprintf("/api/conversations?id=%d", id), "", 200)
		if err := json.Unmarshal(raw, &list); err != nil {
			t.Fatal(err)
		}
		if want == "" {
			if len(list) != 0 {
				t.Fatal("outsider received conversation")
			}
			return
		}
		if len(list) != 1 || list[0].ID != id || list[0].Wallpaper != want {
			t.Fatal("wrong wallpaper projection")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := f.db.QueryRow(f.ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY conversation_id,user_id),'[]')::text FROM conversation_members m WHERE conversation_id=ANY($1::bigint[])", []int64{room, other}).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	channels := make([]string, len(f.users))
	for i, id := range f.users {
		channels[i] = userChannel(id)
	}
	sub := f.rdb.Subscribe(f.ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
	}
	events := func(want bool) {
		t.Helper()
		ctx, stop := context.WithTimeout(f.ctx, 3*time.Second)
		defer stop()
		marker := uuid.NewString()
		if n, err := f.rdb.Publish(ctx, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("wallpaper marker failed", n, err)
		}
		seen := false
		for {
			msg, err := sub.ReceiveMessage(ctx)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var ev realtimeEvent
			if !want || seen || msg.Channel != channels[0] || json.Unmarshal([]byte(msg.Payload), &ev) != nil || ev != (realtimeEvent{Type: "conversation.updated", ConversationID: room}) {
				t.Fatal("wrong wallpaper event or recipient")
			}
			seen = true
		}
		if seen != want {
			t.Fatal("missing wallpaper owner event")
		}
	}
	checkViews := func(want string) {
		t.Helper()
		view(0, room, want)
		view(1, room, want)
		view(2, room, "rose")
		view(0, other, "sand")
		view(3, room, "")
	}
	checkViews("default")
	before := snapshot()
	call(-1, "PUT", path, `{"wallpaper":"blue"}`, 401)
	call(3, "PUT", path, `{"wallpaper":"blue"}`, 403)
	call(0, "PUT", "/api/conversations/no/wallpaper", `{"wallpaper":"blue"}`, 400)
	for _, bad := range []string{`{}`, `{"wallpaper":"BLUE"}`, `{"wallpaper":"unknown"}`, "{", `{"wallpaper":"` + strings.Repeat("x", 300) + `"}`} {
		call(0, "PUT", path, bad, 400)
	}
	events(false)
	if snapshot() != before {
		t.Fatal("rejected wallpaper changed membership")
	}
	for i, color := range []string{"blue", "green", "rose", "sand", "default"} {
		raw := call(i%2, "PUT", path, fmt.Sprintf(`{"wallpaper":%q}`, color), 200)
		var result struct{ Wallpaper string }
		if json.Unmarshal(raw, &result) != nil || result.Wallpaper != color {
			t.Fatal("wrong wallpaper response")
		}
		events(true)
		checkViews(color)
	}

	before = snapshot()
	fn := fmt.Sprintf("wallpaper_commit_%d", room)
	exec("CREATE FUNCTION " + fn + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture wallpaper commit fault'; END $$")
	defer exec("DROP FUNCTION " + fn + "()")
	exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON conversation_members DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d) EXECUTE FUNCTION %s()", fn, room, f.users[0], fn))
	defer exec("DROP TRIGGER IF EXISTS " + fn + " ON conversation_members")
	call(1, "PUT", path, `{"wallpaper":"blue"}`, 503)
	events(false)
	if snapshot() != before {
		t.Fatal("commit failure changed durable membership")
	}
	checkViews("default")
	exec("DROP TRIGGER " + fn + " ON conversation_members")
	call(0, "PUT", path, `{"wallpaper":"blue"}`, 200)
	events(true)
	checkViews("blue")
}
