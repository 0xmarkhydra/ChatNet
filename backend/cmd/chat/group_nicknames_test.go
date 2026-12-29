package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGroupNicknameValidation(t *testing.T) {
	for _, tc := range []struct {
		raw, want string
		ok        bool
	}{
		{"  nickname  ", "nickname", true}, {"", "", true}, {"　　", "", true}, {strings.Repeat("界", 64), strings.Repeat("界", 64), true},
		{strings.Repeat("界", 65), "", false}, {"name\n", "", false}, {"a\u2028b", "", false}, {"a\u2029b", "", false}, {"a\x00b", "", false}, {"\tname", "", false}, {string([]byte{0xff}), "", false},
	} {
		got, ok := validGroupNickname(tc.raw)
		if ok != tc.ok || (ok && got != tc.want) {
			t.Errorf("validation for %q got %q %v", tc.raw, got, ok)
		}
	}
}
func TestGroupNicknamePermissionMatrix(t *testing.T) {
	roles := []string{"owner", "admin", "member", "outsider"}
	for _, actor := range roles {
		for _, target := range roles {
			for _, self := range []bool{false, true} {
				want := actor != "outsider" && target != "outsider" && (self || actor == "owner" || (actor == "admin" && target != "owner"))
				if got := canSetGroupNickname(actor, target, self); got != want {
					t.Errorf("%s %s %v got %v want %v", actor, target, self, got, want)
				}
			}
		}
	}
}

func TestGroupNicknameIntegration(t *testing.T) {
	url, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if url == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var tokens [4]string
	var names [4]string
	for i := range ids {
		names[i] = fmt.Sprintf("groupnick_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		if _, err = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", ids[i], sid); err != nil {
			t.Fatal(err)
		}
		defer rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid))
		tokens[i], err = authx.Sign("synthetic-test", ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	var group, other, direct int64
	for _, dst := range []*int64{&group, &other} {
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','test',$1) RETURNING id`, ids[0]).Scan(dst); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", *dst)
		for i, role := range []string{"owner", "admin", "member"} {
			if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", *dst, ids[i], role); err != nil {
				t.Fatal(err)
			}
		}
	}
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`, directKey(ids[0], ids[2]), ids[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	for _, id := range []int64{ids[0], ids[2]} {
		if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", direct, id); err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: "synthetic-test"}
	mux := http.NewServeMux()
	mux.Handle("GET /api/conversations/{id}/members", authx.CachedSessionMiddleware("synthetic-test", db, rdb, http.HandlerFunc(s.listGroupMembers)))
	mux.Handle("PUT /api/conversations/{id}/members/{userId}/nickname", authx.CachedSessionMiddleware("synthetic-test", db, rdb, http.HandlerFunc(s.setGroupNickname)))
	req := func(actor int, method, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, r)
		if rec.Code != want {
			t.Fatalf("actor %d %s %s: %d want %d %s", actor, method, path, rec.Code, want, rec.Body.String())
		}
		return rec
	}
	memberPath := func(room, target int64) string {
		return fmt.Sprintf("/api/conversations/%d/members/%d/nickname", room, target)
	}
	get := func(actor int, room int64, want int) []groupMember {
		rec := req(actor, "GET", fmt.Sprintf("/api/conversations/%d/members", room), "", want)
		var list []groupMember
		if want == 200 {
			if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil {
				t.Fatal(err)
			}
		}
		return list
	}
	for actor := range ids {
		for target := range ids {
			allowed := actor < 3 && target < 3 && (actor == target || actor == 0 || (actor == 1 && target != 0))
			status := 403
			if allowed {
				status = 200
			}
			req(actor, "PUT", memberPath(group, ids[target]), fmt.Sprintf(`{"nickname":"nickname-%d-%d"}`, actor, target), status)
		}
	}
	req(3, "GET", fmt.Sprintf("/api/conversations/%d/members", group), "", 403)
	req(0, "PUT", memberPath(direct, ids[0]), `{"nickname":"no"}`, 403)
	req(2, "PUT", memberPath(group, ids[2]), `{"nickname":"bad\n"}`, 400)
	req(2, "PUT", memberPath(group, ids[2]), `{}`, 400)
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	events := func(changed bool) {
		t.Helper()
		want := map[string]bool{}
		if changed {
			for _, ch := range channels[:3] {
				want[ch] = true
			}
		}
		marker := "nickname-fixture-" + uuid.NewString()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
			t.Fatal("sentinel", n, e)
		}
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if m.Channel == channels[0] && m.Payload == marker {
				break
			}
			var event realtimeEvent
			if !want[m.Channel] || json.Unmarshal([]byte(m.Payload), &event) != nil || event != (realtimeEvent{Type: "conversation.updated", ConversationID: group}) {
				t.Fatal("unexpected or duplicated nickname event")
			}
			delete(want, m.Channel)
		}
		if len(want) != 0 {
			t.Fatal("missing nickname event", len(want))
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY conversation_id,user_id),'[]') FROM conversation_members m WHERE conversation_id=ANY($1)),
 'audit',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_admin_audit a WHERE conversation_id=ANY($1)))::text`, []int64{group, other, direct}).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	views := func() []string {
		t.Helper()
		var out []string
		for actor := range ids {
			for _, room := range []int64{group, other, direct} {
				want := 403
				if room == direct {
					if actor == 0 || actor == 2 {
						want = 200
					}
				} else if actor < 3 {
					want = 200
				}
				out = append(out, req(actor, "GET", fmt.Sprintf("/api/conversations/%d/members", room), "", want).Body.String())
			}
		}
		return out
	}
	fault := func(table, predicate string, attempt func()) {
		t.Helper()
		before, prior := snapshot(), views()
		exec := func(sql string) {
			t.Helper()
			if _, e := db.Exec(ctx, sql); e != nil {
				t.Fatal(e)
			}
		}
		name := fmt.Sprintf("nickname_commit_%d", group)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture nickname commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		change := "UPDATE"
		if table == "group_admin_audit" {
			change = "INSERT"
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		attempt()
		if snapshot() != before || !slices.Equal(views(), prior) {
			t.Fatal("failed nickname update changed rows, audit or views")
		}
		events(false)
	}
	fault("conversation_members", fmt.Sprintf("NEW.conversation_id=%d AND NEW.user_id=%d", group, ids[2]), func() {
		req(2, "PUT", memberPath(group, ids[2]), `{"nickname":"  visible name  "}`, 500)
	})
	rec := req(2, "PUT", memberPath(group, ids[2]), `{"nickname":"  visible name  "}`, 200)
	if !strings.Contains(rec.Body.String(), "visible name") {
		t.Fatal("trimmed name not returned")
	}
	events(true)
	beforeReplay := snapshot()
	req(2, "PUT", memberPath(group, ids[2]), `{"nickname":"visible name"}`, 200)
	if snapshot() != beforeReplay {
		t.Fatal("unchanged nickname altered rows or audit")
	}
	events(false)
	assertNickname := func(list []groupMember, target int64, nickname string) {
		t.Helper()
		for _, m := range list {
			if m.ID == target {
				if m.Nickname != nickname || m.Username != names[2] || m.DisplayName != names[2] {
					t.Fatalf("member data %+v", m)
				}
				return
			}
		}
		t.Fatal("target missing")
	}
	assertNickname(get(1, group, 200), ids[2], "visible name")
	assertNickname(get(1, other, 200), ids[2], "")
	assertNickname(get(0, direct, 200), ids[2], "")
	// Exercise the Unicode limit through the real write/read path, not only
	// the validator. Other conversations and the account name stay intact.
	maxNickname := strings.Repeat("旅🌍", 32)
	payload := func(value string) string {
		t.Helper()
		b, err := json.Marshal(map[string]string{"nickname": value})
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	req(2, "PUT", memberPath(group, ids[2]), payload("  "+maxNickname+"  "), 200)
	events(true)
	for _, actor := range []int{0, 1, 2} {
		assertNickname(get(actor, group, 200), ids[2], maxNickname)
	}
	assertNickname(get(1, other, 200), ids[2], "")
	assertNickname(get(0, direct, 200), ids[2], "")
	limitRows, limitViews := snapshot(), views()
	req(2, "PUT", memberPath(group, ids[2]), payload(maxNickname), 200)
	events(false)
	req(2, "PUT", memberPath(group, ids[2]), payload(maxNickname+"旅"), 400)
	events(false)
	if snapshot() != limitRows || !slices.Equal(views(), limitViews) {
		t.Fatal("nickname replay or over-limit edit changed durable rows or views")
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != limitRows || !slices.Equal(views(), limitViews) {
		t.Fatal("migration replay changed nickname or unrelated member data")
	}
	events(false)
	fault("group_admin_audit", fmt.Sprintf("NEW.conversation_id=%d AND NEW.actor_id=%d AND NEW.target_user_id=%d AND NEW.action='member.nickname.updated'", group, ids[0], ids[2]), func() {
		req(0, "PUT", memberPath(group, ids[2]), `{"nickname":""}`, 500)
	})
	req(0, "PUT", memberPath(group, ids[2]), `{"nickname":""}`, 200)
	events(true)
	var audit int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND actor_id=$2 AND target_user_id=$3 AND action='member.nickname.updated'`, group, ids[0], ids[2]).Scan(&audit); err != nil || audit < 1 {
		t.Fatalf("audit missing %d %v", audit, err)
	}
	assertNickname(get(1, group, 200), ids[2], "")
	req(2, "PUT", memberPath(group, ids[2]), `{"nickname":"reset me"}`, 200)
	events(true)
	if _, err := db.Exec(ctx, "DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[2]); err != nil {
		t.Fatal(err)
	}
	req(2, "PUT", memberPath(group, ids[2]), `{"nickname":"no"}`, 403)
	if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", group, ids[2]); err != nil {
		t.Fatal(err)
	}
	assertNickname(get(1, group, 200), ids[2], "")
	events(false)
}
