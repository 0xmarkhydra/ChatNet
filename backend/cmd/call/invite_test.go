package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestInviteCallIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	queryTrace := &expiryQueryTrace{}
	cfg.ConnConfig.Tracer = queryTrace
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	redisTrace := &expiryRedisTrace{}
	rdb.AddHook(redisTrace)
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var ids [8]int64
	var tokens [8]string
	for i := range ids {
		name := fmt.Sprintf("invite_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("invite-fixture", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','invite fixture',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,uid,CASE WHEN uid=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) uid", group, ids[0], ids[:4])
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, liveKitURL: "wss://rtc.example.test", liveKitAPIKey: "fixture", liveKitAPISecret: "0123456789abcdef0123456789abcdef"}
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{"POST /api/calls": s.createCall, "POST /api/calls/{id}/join": s.joinCall, "POST /api/calls/{id}/invite": s.inviteCall, "POST /api/calls/{id}/decline": s.declineCall} {
		mux.Handle(route, authx.Middleware("invite-fixture", h))
	}
	req := func(actor int, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	want := func(actor int, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		w := req(actor, path, body)
		if w.Code != status {
			t.Fatalf("actor %d %s status %d want %d: %s", actor, path, w.Code, status, w.Body.String())
		}
		return w
	}
	w := want(0, "/api/calls", fmt.Sprintf(`{"conversationId":%d,"mediaType":"audio"}`, group), 201)
	var c callSession
	if err = json.Unmarshal(w.Body.Bytes(), &c); err != nil || c.ID == "" {
		t.Fatalf("bad call: %v", err)
	}
	defer db.Exec(context.Background(), "DELETE FROM call_sessions WHERE id=$1", c.ID)
	base := "/api/calls/" + c.ID
	path := base + "/invite"
	body := func(i int) string { return fmt.Sprintf(`{"userIds":[%d]}`, ids[i]) }
	want(1, base+"/join", "", 200)
	channels := make([]string, len(ids))
	for i, id := range ids {
		channels[i] = authx.UserChannel(id)
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	want(3, path, body(4), 403)
	want(0, path, body(4), 403)
	want(0, path, body(3), 200)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member'),($1,$3,'member')", group, ids[4], ids[5])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[5])
	want(0, path, body(5), 403)

	// Validate the entire ordered list before clearing any earlier target's
	// old credentials or inviting them. Check both directions of blocking.
	staleKey := publicKeyRedisKey(c.ID, ids[4])
	if err = rdb.Set(ctx, staleKey, "fixture-stale", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	defer rdb.Del(context.Background(), staleKey)
	mixed := fmt.Sprintf(`{"userIds":[%d,%d]}`, ids[4], ids[5])
	for _, tc := range []struct {
		first, second int64
		message       string
	}{
		{ids[5], ids[6], "blocked participants cannot share a call"},
		{ids[6], ids[5], "invitation target is not a group member"},
		{ids[4], ids[6], "invitation target is not a group member"},
	} {
		w := want(1, path, fmt.Sprintf(`{"userIds":[%d,%d]}`, tc.first, tc.second), 403)
		if !strings.Contains(w.Body.String(), tc.message) {
			t.Fatal("wrong first rejected target")
		}
	}

	for _, reverse := range []bool{false, true} {
		if reverse {
			exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[5])
			exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[5], ids[1])
		}
		want(1, path, mixed, 403)
		var count int
		if err = db.QueryRow(ctx, "SELECT count(*) FROM call_participants WHERE call_id=$1 AND user_id=$2", c.ID, ids[4]).Scan(&count); err != nil || count != 0 {
			t.Fatal("partial invitation after blocked target", count, err)
		}
		if n, e := rdb.Exists(ctx, staleKey).Result(); e != nil || n != 1 {
			t.Fatal("invalid batch cleared earlier target credentials", e)
		}
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[5], ids[1])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[5])
	// Mixed roles, duplicates and input order must follow the same contract.
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member'),($1,$3,'admin')", group, ids[6], ids[7])
	var keys []string
	for _, target := range ids[6:] {
		for _, key := range []string{publicKeyRedisKey(c.ID, target), envelopeRedisKey(c.ID, target), translationConsentKey(c.ID, target)} {
			keys = append(keys, key)
			if err = rdb.Set(ctx, key, "fixture-stale", time.Minute).Err(); err != nil {
				t.Fatal(err)
			}
		}
	}
	defer rdb.Del(context.Background(), keys...)
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	multiBody := fmt.Sprintf(`{"userIds":[%d,%d,%d]}`, ids[7], ids[6], ids[7])
	snapshot := func() string {
		t.Helper()
		var out string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'call',(SELECT to_jsonb(cs) FROM call_sessions cs WHERE id=$1),
 'participants',(SELECT jsonb_agg(to_jsonb(cp) ORDER BY user_id) FROM call_participants cp WHERE call_id=$1),
 'revocations',(SELECT jsonb_agg(to_jsonb(r) ORDER BY id) FROM call_revocations r WHERE call_id=$1))::text`, c.ID).Scan(&out); e != nil {
			t.Fatal(e)
		}
		return out
	}
	// Nonjoined invitees' stale credentials are intentionally cleared
	// before COMMIT. Already joined members' credentials must not change.
	activeKeys := []string{publicKeyRedisKey(c.ID, ids[0]), envelopeRedisKey(c.ID, ids[0]), translationConsentKey(c.ID, ids[0]), publicKeyRedisKey(c.ID, ids[1]), envelopeRedisKey(c.ID, ids[1]), translationConsentKey(c.ID, ids[1])}
	defer rdb.Del(context.Background(), activeKeys...)
	activeExpiry := make(map[string]time.Duration, len(activeKeys))
	for _, key := range activeKeys {
		if e := rdb.Set(ctx, key, "fixture-current", 5*time.Minute).Err(); e != nil {
			t.Fatal(e)
		}
		expiry, e := rdb.PExpireTime(ctx, key).Result()
		if e != nil || expiry <= 0 {
			t.Fatal("missing active credential expiry", e)
		}
		activeExpiry[key] = expiry
	}
	checkActive := func() {
		t.Helper()
		for _, key := range activeKeys {
			value, e := rdb.Get(ctx, key).Result()
			expiry, e2 := rdb.PExpireTime(ctx, key).Result()
			if e != nil || e2 != nil || value != "fixture-current" || expiry != activeExpiry[key] {
				t.Fatal("joined participant credential changed", e, e2)
			}
		}
	}
	fault := func(change string, target int64, actor int, body string, stale []string) {
		t.Helper()
		before := snapshot()
		withCallParticipantCommitFault(t, exec, target, change, fmt.Sprintf("NEW.call_id='%s' AND NEW.user_id=%d", c.ID, target), func() {
			want(actor, path, body, 503)
			if snapshot() != before {
				t.Fatal("failed invite commit changed calls, participants or revocations")
			}
			checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
			if n, e := rdb.Exists(ctx, stale...).Result(); e != nil || n != 0 {
				t.Fatal("stale credentials not cleared fail-closed", n, e)
			}
			checkActive()
		})
	}
	fault("INSERT", ids[7], 1, multiBody, keys)
	// Re-seed the same stale synthetic keys so the original success-path
	// credential purge assertion stays meaningful after the failure case.
	for _, key := range keys {
		if e := rdb.Set(ctx, key, "fixture-stale", time.Minute).Err(); e != nil {
			t.Fatal(e)
		}
	}
	queryTrace.queries.Store(0)
	redisTrace.trips.Store(0)
	multi := want(1, path, multiBody, 200)
	if q := queryTrace.queries.Load(); q > 8 {
		t.Fatalf("batch invite used %d SQL queries", q)
	}
	if trips := redisTrace.trips.Load(); trips > 5 {
		t.Fatalf("batch invite used %d Redis round trips", trips)
	}

	var batch struct {
		Invited []int64 `json:"invitedUserIds"`
	}
	if err = json.Unmarshal(multi.Body.Bytes(), &batch); err != nil || len(batch.Invited) != 2 || batch.Invited[0] != ids[7] || batch.Invited[1] != ids[6] {
		t.Fatal("batch invitation order or deduplication changed", err)
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "call.created", c.ID, group, channels[6], channels[7])
	if count, e := rdb.Exists(ctx, keys...).Result(); e != nil || count != 0 {
		t.Fatal("stale batch credentials remained", e)
	}
	for i, role := range []string{"participant", "cohost"} {
		var got string
		if e := db.QueryRow(ctx, "SELECT role FROM call_participants WHERE call_id=$1 AND user_id=$2", c.ID, ids[6+i]).Scan(&got); e != nil || got != role {
			t.Fatal("batch role", got, e)
		}
	}
	multi = want(1, path, multiBody, 200)
	if err = json.Unmarshal(multi.Body.Bytes(), &batch); err != nil || len(batch.Invited) != 0 {
		t.Fatal("repeat batch not idempotent", err)
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	if err = rdb.Set(ctx, translationConsentKey(c.ID, ids[4]), "true", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	if err = rdb.Set(ctx, publicKeyRedisKey(c.ID, ids[4]), "old-key", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	type result struct{ status, count int }
	done := make(chan result, 2)
	start := make(chan struct{})
	for _, i := range []int{0, 1} {
		go func(actor int) {
			<-start
			w := req(actor, path, body(4))
			var resp struct {
				Invited []int64 `json:"invitedUserIds"`
			}
			_ = json.Unmarshal(w.Body.Bytes(), &resp)
			done <- result{w.Code, len(resp.Invited)}
		}(i)
	}
	close(start)
	a, b := <-done, <-done
	if a.status != 200 || b.status != 200 || a.count+b.count != 1 {
		t.Fatalf("duplicate invite %+v %+v", a, b)
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "call.created", c.ID, group, channels[4])
	for _, key := range []string{translationConsentKey(c.ID, ids[4]), publicKeyRedisKey(c.ID, ids[4])} {
		if n, e := rdb.Exists(ctx, key).Result(); e != nil || n != 0 {
			t.Fatal("old consent/key not cleared", e)
		}
	}
	checkActive()
	if e := sub.Close(); e != nil {
		t.Fatal(e)
	}
	want(4, base+"/join", "", 200)
	want(2, base+"/decline", "", 200)
	want(0, path, body(2), 409)
	var job callRevocation
	job.Reason = "participant_left"
	job.CallID = c.ID
	job.ConversationID = group
	job.TargetUserID = ids[2]
	job.ActorUserID = ids[2]
	if err = db.QueryRow(ctx, "SELECT id,created_at FROM call_revocations WHERE call_id=$1 AND target_user_id=$2 AND reason='participant_left' AND processed_at IS NULL", c.ID, ids[2]).Scan(&job.ID, &job.CreatedAt); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM call_revocations WHERE id=$1", job.ID)
	revoker := &server{db: db, redis: rdb}
	if _, err = revoker.processCallRevocation(ctx, job); err != nil {
		t.Fatal(err)
	}
	exec("UPDATE call_revocations SET processed_at=NOW() WHERE id=$1", job.ID)
	sub = rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	formerKeys := []string{publicKeyRedisKey(c.ID, ids[2]), envelopeRedisKey(c.ID, ids[2]), translationConsentKey(c.ID, ids[2])}
	defer rdb.Del(context.Background(), formerKeys...)
	for _, key := range formerKeys {
		if e := rdb.Set(ctx, key, "fixture-former", time.Minute).Err(); e != nil {
			t.Fatal(e)
		}
	}
	// A joined participant other than the original inviter retries the old
	// declined invitation; only the successful COMMIT can reopen it.
	fault("UPDATE", ids[2], 4, body(2), formerKeys)
	w = want(0, path, body(2), 200)
	if !strings.Contains(w.Body.String(), fmt.Sprintf("[%d]", ids[2])) {
		t.Fatal("declined member not invited")
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "call.created", c.ID, group, channels[2])
	afterReinvite := snapshot()
	w = want(4, path, body(2), 200)
	if e := json.Unmarshal(w.Body.Bytes(), &batch); e != nil || len(batch.Invited) != 0 || snapshot() != afterReinvite {
		t.Fatal("repeat re-invite changed durable state", e)
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	checkActive()
	if e := sub.Close(); e != nil {
		t.Fatal(e)
	}
	want(2, base+"/join", "", 200)
	// The invite endpoint itself rejects a new target at full capacity.
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[5])
	prefix := fmt.Sprintf("invite_capacity_%d_", time.Now().UnixNano())
	defer db.Exec(context.Background(), "DELETE FROM users WHERE username LIKE $1", prefix+"%")
	exec(`WITH new_users AS (
		INSERT INTO users(email,username,password_hash,display_name)
		SELECT $1||n::text||'@example.invalid',$1||n::text,'!',$1||n::text FROM generate_series(1,$2::int) n RETURNING id),
		members AS (INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $3,id,'member' FROM new_users RETURNING user_id)
		INSERT INTO call_participants(call_id,user_id,role,joined_at) SELECT $4,user_id,'participant',NOW() FROM members`, prefix, maxCallParticipants-4, group, c.ID)
	want(0, path, body(5), 409)
	exec("UPDATE call_sessions SET status='ended',ended_at=NOW() WHERE id=$1", c.ID)
	want(0, path, body(3), 409)
	var direct int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", fmt.Sprintf("%d:%d", ids[0], ids[1]), ids[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member'),($1,$3,'member')", direct, ids[0], ids[1])
	w = want(0, "/api/calls", fmt.Sprintf(`{"conversationId":%d,"mediaType":"audio"}`, direct), 201)
	var directCall callSession
	if err = json.Unmarshal(w.Body.Bytes(), &directCall); err != nil || directCall.ID == "" {
		t.Fatal("bad direct fixture", err)
	}
	defer db.Exec(context.Background(), "DELETE FROM call_sessions WHERE id=$1", directCall.ID)
	want(0, "/api/calls/"+directCall.ID+"/invite", body(5), 409)
	limited := false
	for range 21 {
		status := req(1, path, body(3)).Code
		if status == 429 {
			limited = true
			break
		}
		if status != 409 {
			t.Fatalf("unexpected invite rate test status %d", status)
		}
	}
	if !limited {
		t.Fatal("invite rate limit not enforced")
	}
}
