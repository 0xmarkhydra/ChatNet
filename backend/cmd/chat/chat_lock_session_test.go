package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
)

func TestChatLockSessionIsolationIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room := f.group(t, false)
	const secret = "chat-lock-session-fixture"
	t.Setenv("CHAT_LOCK_PEPPER", secret)
	var tokens [4]string
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i, actor := range []int{0, 0, 1, 3} {
		sid := uuid.NewString()
		uid := f.users[actor]
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", sid, uid, sid)
		key := chatLockSessionKey(uid, sid)
		t.Cleanup(func() {
			ctx, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := f.rdb.Del(ctx, key).Err(); err != nil {
				t.Error(err)
			}
		})
		var err error
		tokens[i], err = authx.Sign(secret, uid, "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"GET /api/chat-lock":                  s.getChatLockStatus,
		"POST /api/chat-lock/unlock":          s.unlockChatLock,
		"POST /api/chat-lock/lock":            s.lockChatLock,
		"PUT /api/conversations/{id}/lock":    s.setConversationLock,
		"DELETE /api/conversations/{id}/lock": s.setConversationLock,
	} {
		mux.Handle(route, authx.SessionMiddleware(secret, f.db, h))
	}
	call := func(device int, method, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(f.ctx)
		if device >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[device])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != want {
			t.Fatalf("%s %s device %d: status %d want %d", method, path, device, w.Code, want)
		}
		return w
	}
	status := func(device int, enabled, unlocked bool, ids ...int64) {
		t.Helper()
		w := call(device, "GET", "/api/chat-lock", "", 200)
		var v struct {
			Enabled               bool
			Unlocked              bool
			UnlockExpiresAt       *time.Time
			LockedConversationIDs []int64
		}
		if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil {
			t.Fatal(err)
		}
		if w.Header().Get("Cache-Control") != "no-store" || v.Enabled != enabled || v.Unlocked != unlocked || !slices.Equal(v.LockedConversationIDs, ids) || (v.UnlockExpiresAt != nil) != unlocked {
			t.Fatal("chat lock status leaked IDs or differed from session state")
		}
		if unlocked && (time.Until(*v.UnlockExpiresAt) <= 0 || time.Until(*v.UnlockExpiresAt) > chatLockUnlockTTL+time.Second) {
			t.Fatal("wrong unlock TTL")
		}
	}
	path := fmt.Sprintf("/api/conversations/%d/lock", room)
	snapshot := func() string {
		t.Helper()
		var raw string
		if err := f.db.QueryRow(f.ctx, "SELECT jsonb_agg(to_jsonb(m) ORDER BY user_id)::text FROM conversation_members m WHERE conversation_id=$1", room).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	call(-1, "GET", "/api/chat-lock", "", 401)
	status(0, false, false)
	status(1, false, false)
	call(0, "PUT", path, "", 428)
	hash, err := hashChatLockPIN([]byte(secret), f.users[0], "123456")
	if err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO user_chat_locks(user_id,pin_hash) VALUES($1,$2)", f.users[0], hash)
	status(0, true, false)
	call(0, "PUT", path, "", 200)
	first := snapshot()
	call(0, "PUT", path, "", 200)
	if snapshot() != first {
		t.Fatal("lock retry changed membership")
	}
	status(0, true, false)
	status(1, true, false)
	status(2, false, false)
	status(3, false, false)
	call(1, "DELETE", path, "", 423)
	call(2, "PUT", path, "", 428)
	call(3, "DELETE", path, "", 423)
	if snapshot() != first {
		t.Fatal("denied request changed locked membership")
	}
	const unlock, lock = "/api/chat-lock/unlock", "/api/chat-lock/lock"
	call(0, "POST", unlock, `{"pin":"123456"}`, 200)
	status(0, true, true, room)
	status(1, true, false)
	call(1, "POST", unlock, `{"pin":"123456"}`, 200)
	status(1, true, true, room)
	call(0, "POST", lock, "", 200)
	status(0, true, false)
	status(1, true, true, room)

	fn := fmt.Sprintf("chat_lock_commit_%d", room)
	exec("CREATE FUNCTION " + fn + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture chat lock commit fault'; END $$")
	defer exec("DROP FUNCTION " + fn + "()")
	exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON conversation_members DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d) EXECUTE FUNCTION %s()", fn, room, f.users[0], fn))
	defer exec("DROP TRIGGER IF EXISTS " + fn + " ON conversation_members")
	call(1, "DELETE", path, "", 503)
	if snapshot() != first {
		t.Fatal("failed unlock changed durable membership")
	}
	status(1, true, true, room)
	exec("DROP TRIGGER " + fn + " ON conversation_members")
	call(1, "DELETE", path, "", 200)
	status(1, true, true)
	status(0, true, false)
	status(2, false, false)
	var locked int
	if err := f.db.QueryRow(f.ctx, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND locked_at IS NOT NULL", room).Scan(&locked); err != nil || locked != 0 {
		t.Fatal("retry failed to clear exact membership lock", locked, err)
	}
}
