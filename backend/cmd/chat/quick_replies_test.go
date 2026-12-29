package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func TestQuickRepliesSyncRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	const secret = "quick-replies-recovery-fixture"
	const base = "/api/chat/quick-replies"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	owner, peer := f.users[0], f.users[1]
	// The third token belongs to the owner, but has an independent durable session.
	for i, user := range []int64{owner, peer, owner} {
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", user, sid)
		var err error
		f.tokens[i], err = authx.Sign(secret, user, "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: f.db, redis: f.rdb}
	f.mux = http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"GET " + base:               s.listQuickReplies,
		"PUT " + base + "/{key}":    s.mutateQuickReply,
		"DELETE " + base + "/{key}": s.mutateQuickReply,
	} {
		f.mux.Handle(route, authx.SessionMiddleware(secret, f.db, h))
	}
	read := func(actor int) []quickReply {
		t.Helper()
		w := f.request(t, actor, "GET", base, "", 200)
		var got []quickReply
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || got == nil || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("invalid or cacheable quick reply list", err)
		}
		return got
	}
	check := func(want []quickReply) {
		t.Helper()
		for _, actor := range []int{0, 2} {
			if !slices.Equal(read(actor), want) {
				t.Fatalf("owner device %d has unexpected replies", actor)
			}
		}
		if !slices.Equal(read(1), []quickReply{{"greet", "Peer only"}}) {
			t.Fatal("peer's same-key reply changed or was disclosed")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := f.db.QueryRow(f.ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY user_id,shortcut),'[]')::text FROM chat_quick_replies q WHERE user_id IN ($1,$2)", owner, peer).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	f.request(t, 1, "PUT", base+"/greet", `{"text":"Peer only"}`, 200)
	check(nil)
	fault := func(operation, method, body string, want []quickReply) {
		t.Helper()
		before := snapshot()
		ident := pgx.Identifier{fmt.Sprintf("quick_reply_commit_%d", owner)}.Sanitize()
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture quick reply commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		row := "NEW"
		if operation == "DELETE" {
			row = "OLD"
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON chat_quick_replies DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.user_id=%d) EXECUTE FUNCTION %s()", ident, operation, row, owner, ident))
		defer exec("DROP TRIGGER " + ident + " ON chat_quick_replies")
		f.request(t, 0, method, base+"/greet", body, 503)
		if snapshot() != before {
			t.Fatal("failed mutation changed committed rows")
		}
		check(want)
	}
	initial := []quickReply{{"greet", "Xin chào 🌍"}}
	fault("INSERT", "PUT", `{"text":"Xin chào 🌍"}`, nil)
	f.request(t, 2, "PUT", base+"/%20GREET%20", `{"text":"  Xin chào 🌍  "}`, 200)
	check(initial)
	fault("UPDATE", "PUT", `{"text":"Bản mới"}`, initial)
	f.request(t, 2, "PUT", base+"/greet", `{"text":"Bản mới"}`, 200)
	updated := []quickReply{{"greet", "Bản mới"}}
	check(updated)
	fault("DELETE", "DELETE", "", updated)
	f.request(t, 2, "DELETE", base+"/greet", "", 200)
	f.request(t, 0, "DELETE", base+"/greet", "", 200)
	check(nil)

	maxText := strings.Repeat("🌍", 4000)
	payload := func(v string) string {
		b, err := json.Marshal(map[string]string{"text": v})
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	maxKey := strings.Repeat("a", 32)
	f.request(t, 0, "PUT", base+"/"+maxKey, payload(maxText), 200)
	check([]quickReply{{maxKey, maxText}})
	before := snapshot()
	for _, tc := range []struct{ key, body string }{
		{strings.Repeat("a", 33), `{"text":"too long key"}`},
		{"bad!", `{"text":"invalid key"}`},
		{"empty", `{"text":"  "}`},
		{"long", payload(maxText + "🌍")},
		{"malformed", `{"text":`},
		{"oversize", payload(strings.Repeat("x", 32768))},
	} {
		f.request(t, 2, "PUT", base+"/"+tc.key, tc.body, 400)
	}
	if snapshot() != before {
		t.Fatal("validation changed committed replies")
	}
	// Populate only this synthetic owner's remaining slots, then race two valid devices.
	exec("INSERT INTO chat_quick_replies(user_id,shortcut,body) SELECT $1,'slot_'||lpad(i::text,3,'0'),'fixture' FROM generate_series(1,98) i", owner)
	f.count(t, 99, "SELECT count(*) FROM chat_quick_replies WHERE user_id=$1", owner)
	hold, err := f.db.Begin(f.ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer hold.Rollback(f.ctx)
	var holder int
	if err = hold.QueryRow(f.ctx, "SELECT pg_backend_pid() FROM users WHERE id=$1 FOR UPDATE", owner).Scan(&holder); err != nil {
		t.Fatal(err)
	}
	type result struct {
		key    string
		status int
	}
	done := make(chan result, 2)
	for i, key := range []string{"race_a", "race_b"} {
		actor := i * 2
		go func() { done <- result{key, f.call(f.ctx, actor, "PUT", base+"/"+key, `{"text":"last slot"}`).Code} }()
	}
	// Hold both requests at the real per-user row lock (directly or through the waiter).
	deadline := time.Now().Add(5 * time.Second)
	for {
		var waiting, directlyBlocked int
		if err = f.db.QueryRow(f.ctx, "SELECT count(*),count(*) FILTER (WHERE $2::int=ANY(pg_blocking_pids(pid))) FROM pg_stat_activity WHERE application_name=$1 AND cardinality(pg_blocking_pids(pid))>0 AND query LIKE 'SELECT id FROM users WHERE id=%FOR UPDATE'", f.app, holder).Scan(&waiting, &directlyBlocked); err != nil {
			t.Fatal(err)
		}
		if waiting == 2 && directlyBlocked > 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("both devices did not reach the user lock")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err = hold.Commit(f.ctx); err != nil {
		t.Fatal(err)
	}
	var won, lost string
	for range 2 {
		select {
		case r := <-done:
			switch r.status {
			case 200:
				won = r.key
			case 409:
				lost = r.key
			default:
				t.Fatalf("unexpected concurrent status %d", r.status)
			}
		case <-f.ctx.Done():
			t.Fatal("concurrent quick reply request timed out")
		}
	}
	if won == "" || lost == "" {
		t.Fatal("expected one last-slot success and one conflict")
	}
	f.count(t, 100, "SELECT count(*) FROM chat_quick_replies WHERE user_id=$1", owner)
	f.count(t, 1, "SELECT count(*) FROM chat_quick_replies WHERE user_id=$1 AND shortcut=$2 AND body='last slot'", owner, won)
	f.count(t, 0, "SELECT count(*) FROM chat_quick_replies WHERE user_id=$1 AND shortcut=$2", owner, lost)
	f.request(t, 0, "PUT", base+"/"+won, `{"text":"edited at limit"}`, 200)
	f.request(t, 2, "PUT", base+"/"+lost, `{"text":"extra"}`, 409)
	list := read(0)
	f.count(t, 1, "SELECT count(*) FROM chat_quick_replies WHERE user_id=$1 AND shortcut=$2 AND body='edited at limit'", owner, won)
	if !slices.Contains(list, quickReply{won, "edited at limit"}) || len(list) != 100 || !slices.Equal(list, read(2)) || !slices.Equal(read(1), []quickReply{{"greet", "Peer only"}}) {
		t.Fatal("last-slot updates did not synchronize or crossed accounts")
	}
	before = snapshot()
	if err = database.Migrate(f.ctx, f.db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before || !slices.Equal(list, read(2)) {
		t.Fatal("migration replay changed quick replies")
	}
	t.Run("full_library_delete_refill_and_replay", func(t *testing.T) {
		want := []quickReply{{maxKey, maxText}, {won, "edited at limit"}}
		for i := 1; i <= 98; i++ {
			want = append(want, quickReply{fmt.Sprintf("slot_%03d", i), "fixture"})
		}
		sortReplies := func() {
			slices.SortFunc(want, func(a, b quickReply) int { return strings.Compare(a.Key, b.Key) })
		}
		sortReplies()
		check(want)
		for i, key := range []string{"slot_001", "slot_050", "slot_098"} {
			actor := 2 * (i % 2)
			f.request(t, actor, "DELETE", base+"/"+key, "", 200)
			want = slices.DeleteFunc(want, func(r quickReply) bool { return r.Key == key })
			check(want)
			state := snapshot()
			f.request(t, 2-actor, "DELETE", base+"/"+key, "", 200)
			if snapshot() != state {
				t.Fatal("delete replay changed the remaining library")
			}
		}
		for i, item := range []quickReply{
			{"slot_050", "Hẹn gặp tại Hà Nội 🌍\n09:30"},
			{lost, "旅の準備 / 여행 준비"},
			{"travel_return", "回程安排 / Return journey"},
		} {
			actor := 2 * (i % 2)
			f.request(t, actor, "PUT", base+"/"+item.Key, payload(item.Text), 200)
			want = append(want, item)
			sortReplies()
			check(want)
			state := snapshot()
			f.request(t, 2-actor, "PUT", base+"/"+item.Key, payload(item.Text), 200)
			if snapshot() != state {
				t.Fatal("refill replay changed the library")
			}
		}
		f.count(t, 100, "SELECT count(*) FROM chat_quick_replies WHERE user_id=$1", owner)
		state := snapshot()
		if err := database.Migrate(f.ctx, f.db); err != nil {
			t.Fatal(err)
		}
		check(want)
		if snapshot() != state {
			t.Fatal("migration changed the refilled library")
		}
	})
}
