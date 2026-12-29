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
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGroupPollsIntegration(t *testing.T) {
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := disposableChatDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "group-poll-synthetic"
	ids := make([]int64, 4)
	tokens := make([]string, 4)
	names := make([]string, 4)
	for i := range ids {
		name := fmt.Sprintf("poll_%d_%d", time.Now().UnixNano(), i)
		names[i] = name
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','poll test',$1) RETURNING id`, ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "admin", "member", "member"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"POST /api/conversations/{id}/activities":                      s.createGroupActivity,
		"GET /api/conversations/{id}/activities":                       s.listGroupActivities,
		"POST /api/conversations/{id}/activities/{activityId}/vote":    s.voteGroupActivity,
		"POST /api/conversations/{id}/activities/{activityId}/close":   s.changeGroupPoll,
		"POST /api/conversations/{id}/activities/{activityId}/options": s.changeGroupPoll,
		"PUT /api/conversations/{id}/activities/{activityId}/pin":      s.setGroupActivityPin,
		"DELETE /api/conversations/{id}/activities/{activityId}/pin":   s.setGroupActivityPin,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	base := fmt.Sprintf("/api/conversations/%d/activities", room)
	request := func(user int, method, path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		return w
	}
	call := func(user int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(user, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	create := func(body string) int64 {
		t.Helper()
		var reply struct {
			ActivityID int64 `json:"activityId"`
		}
		if err := json.Unmarshal(call(0, "POST", base, body, 201), &reply); err != nil {
			t.Fatal(err)
		}
		return reply.ActivityID
	}
	path := func(id int64, suffix string) string { return fmt.Sprintf("%s/%d/%s", base, id, suffix) }
	load := func(user int, id int64) groupActivity {
		t.Helper()
		var reply struct {
			Activities []groupActivity `json:"activities"`
		}
		if err := json.Unmarshal(call(user, "GET", base, "", 200), &reply); err != nil {
			t.Fatal(err)
		}
		for _, a := range reply.Activities {
			if a.ID == id {
				return a
			}
		}
		t.Fatalf("missing poll %d", id)
		return groupActivity{}
	}
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
	withEvents := func(want bool, attempt func()) {
		t.Helper()
		sub := rdb.Subscribe(ctx, channels...)
		defer sub.Close()
		for range channels {
			if _, err := sub.Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		attempt()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "poll-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("poll marker", n, err)
		}
		expected := map[string]bool{}
		if want {
			for _, channel := range channels {
				expected[channel] = true
			}
		}
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var v realtimeEvent
			if !expected[msg.Channel] || json.Unmarshal([]byte(msg.Payload), &v) != nil || v != (realtimeEvent{Type: "group.activity", ConversationID: room}) {
				t.Fatal("unexpected or duplicate poll event")
			}
			delete(expected, msg.Channel)
		}
		if len(expected) != 0 {
			t.Fatal("missing poll events")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'activities',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_activities a WHERE conversation_id=$1),
 'votes',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY v.activity_id,v.user_id),'[]') FROM group_activity_votes v JOIN group_activities a ON a.id=v.activity_id WHERE a.conversation_id=$1),
 'events',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM group_activity_events e WHERE conversation_id=$1),
 'notifications',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM activity_notifications n WHERE conversation_id=$1))::text`, room).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(table, event, predicate string, actor int, method, endpoint, body string) {
		t.Helper()
		before := snapshot()
		views := make([]string, len(ids))
		for i := range ids {
			views[i] = string(call(i, "GET", base, "", 200))
		}
		name := fmt.Sprintf("fixture_poll_commit_%d", room)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture poll commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, event, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		withEvents(false, func() { call(actor, method, endpoint, body, 500) })
		if snapshot() != before {
			t.Fatal("failed poll operation changed durable rows", table, event)
		}
		for i := range ids {
			if string(call(i, "GET", base, "", 200)) != views[i] {
				t.Fatal("failed poll operation changed member projection", i)
			}
		}
	}
	failCommit("group_activities", "INSERT", fmt.Sprintf("NEW.conversation_id=%d", room), 0, "POST", base, `{"kind":"poll","title":"Old","options":["A","B"]}`)
	// Legacy rows have no option_indices; a migration replay and the new read
	// path must preserve their counts, selection and original single-choice API.
	legacy := create(`{"kind":"poll","title":"Old","options":["A","B"]}`)
	exec("INSERT INTO group_activity_votes(activity_id,user_id,option_index) VALUES($1,$2,0)", legacy, ids[2])
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if a := load(2, legacy); a.MultipleChoice || a.Anonymous || a.Closed || !slices.Equal(a.Counts, []int{1, 0}) || a.MyVote == nil || *a.MyVote != 0 || !slices.Equal(a.MyVotes, []int{0}) {
		t.Fatalf("legacy vote: %+v", a)
	}
	failCommit("group_activity_votes", "UPDATE", fmt.Sprintf("NEW.activity_id=%d AND NEW.user_id=%d", legacy, ids[2]), 2, "POST", path(legacy, "vote"), `{"optionIndex":1}`)
	call(2, "POST", path(legacy, "vote"), `{"optionIndex":1}`, 200)
	call(2, "POST", path(legacy, "vote"), `{"optionIndices":[0,1]}`, 400)
	if a := load(2, legacy); !slices.Equal(a.Counts, []int{0, 1}) {
		t.Fatalf("old API counts: %v", a.Counts)
	}
	anon := create(`{"kind":"poll","title":"Anonymous","options":["A","B"],"multipleChoice":true,"anonymous":true}`)
	failCommit("group_activities", "UPDATE", fmt.Sprintf("NEW.id=%d", anon), 2, "POST", path(anon, "options"), `{"option":"C"}`)
	withEvents(true, func() { call(2, "POST", path(anon, "options"), `{"option":"C"}`, 200) })
	call(1, "POST", path(anon, "options"), `{"option":" c "}`, 409)
	failCommit("group_activity_votes", "INSERT", fmt.Sprintf("NEW.activity_id=%d AND NEW.user_id=%d", anon, ids[2]), 2, "POST", path(anon, "vote"), `{"optionIndices":[2,0]}`)
	withEvents(true, func() { call(2, "POST", path(anon, "vote"), `{"optionIndices":[2,0]}`, 200) })
	call(3, "POST", path(anon, "vote"), `{"optionIndices":[1,2]}`, 200)
	call(3, "POST", path(anon, "vote"), `{"optionIndices":[2,2]}`, 400)
	call(3, "POST", path(anon, "vote"), `{"optionIndex":0,"optionIndices":[1]}`, 400)
	if a := load(2, anon); !a.Anonymous || !a.MultipleChoice || !slices.Equal(a.MyVotes, []int{0, 2}) || !slices.Equal(a.Counts, []int{1, 1, 2}) {
		t.Fatalf("multi choice: %+v", a)
	}
	// Anonymous poll must never create identity-bearing vote events or notifications.
	var count int
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM group_activity_events WHERE activity_id=$1 AND kind IN ('voted','vote_changed'))+(SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND kind='group_vote')`, anon).Scan(&count); err != nil || count != 0 {
		t.Fatalf("anonymous identity rows %d %v", count, err)
	}
	var output struct {
		Events []groupActivityEvent `json:"events"`
	}
	if err = json.Unmarshal(call(0, "GET", base, "", 200), &output); err != nil {
		t.Fatal(err)
	}
	for _, e := range output.Events {
		if e.ActivityID == anon && (e.Kind == "voted" || e.Kind == "vote_changed" || e.ActorName == names[2] || e.ActorName == names[3]) {
			t.Fatalf("anonymous voter exposed: %+v", e)
		}
	}
	// A pin changes only the activity's pin metadata, not its anonymous
	// votes or notifications. Exact retries must not emit duplicate events.
	pin := path(anon, "pin")
	beforePin := snapshot()
	failCommit("group_activities", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.pinned_at IS NOT NULL", anon), 0, "PUT", pin, "")
	pinCall := func(actor int, method string, pinned, changed bool) {
		t.Helper()
		var response struct {
			ActivityID      int64
			Pinned, Changed bool
		}
		if err := json.Unmarshal(call(actor, method, pin, "", 200), &response); err != nil || response.ActivityID != anon || response.Pinned != pinned || response.Changed != changed {
			t.Fatal("activity pin result incorrect", response, err)
		}
		for i := range ids {
			if (load(i, anon).PinnedAt != nil) != pinned {
				t.Fatal("activity pin projection incorrect", i)
			}
		}
	}
	withEvents(true, func() { pinCall(0, "PUT", true, true) })
	pinned := snapshot()
	withEvents(false, func() { pinCall(0, "PUT", true, false) })
	if snapshot() != pinned {
		t.Fatal("duplicate pin changed activity state")
	}
	failCommit("group_activities", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.pinned_at IS NULL", anon), 0, "DELETE", pin, "")
	withEvents(true, func() { pinCall(0, "DELETE", false, true) })
	withEvents(false, func() { pinCall(0, "DELETE", false, false) })
	if snapshot() != beforePin {
		t.Fatal("pin/unpin changed poll data beyond pin metadata")
	}
	call(2, "POST", path(anon, "close"), "", 403)
	failCommit("group_activities", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.poll_closed_at IS NOT NULL", anon), 1, "POST", path(anon, "close"), "")
	res := make(chan int, 2)
	go func() { res <- request(2, "POST", path(anon, "vote"), `{"optionIndices":[1]}`).Code }()
	go func() { res <- request(1, "POST", path(anon, "close"), "").Code }()
	a, b := <-res, <-res
	if !(a == 200 && b == 200 || a == 200 && b == 409 || a == 409 && b == 200) {
		t.Fatalf("close/vote race: %d %d", a, b)
	}
	if !load(0, anon).Closed {
		t.Fatal("not closed")
	}
	call(2, "POST", path(anon, "vote"), `{"optionIndex":0}`, 409)
	call(2, "POST", path(anon, "options"), `{"option":"D"}`, 409)
	future := time.Now().Add(time.Hour).Format(time.RFC3339Nano)
	auto := create(fmt.Sprintf(`{"kind":"poll","title":"Timed","options":["A","B"],"closesAt":%q}`, future))
	exec("UPDATE group_activities SET poll_closes_at=NOW()-interval '1 second' WHERE id=$1", auto)
	if !load(0, auto).Closed {
		t.Fatal("expired poll still open")
	}
	call(2, "POST", path(auto, "vote"), `{"optionIndex":1}`, 409)
	// A vote queued behind the group lock must check the deadline after the
	// lock is acquired, not use the transaction's older NOW() value.
	waiting := create(fmt.Sprintf(`{"kind":"poll","title":"Waiting","options":["A","B"],"closesAt":%q}`, future))
	held, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer held.Rollback(context.Background())
	var holder int
	if err = held.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if _, err = held.Exec(ctx, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", room); err != nil {
		t.Fatal(err)
	}
	waitingResult := make(chan int, 1)
	go func() { waitingResult <- request(2, "POST", path(waiting, "vote"), `{"optionIndex":0}`).Code }()
	var started *time.Time
	for started == nil {
		if err = db.QueryRow(ctx, "SELECT max(xact_start) FROM pg_stat_activity WHERE $1=ANY(pg_blocking_pids(pid))", holder).Scan(&started); err != nil {
			t.Fatal(err)
		}
		if started == nil {
			select {
			case status := <-waitingResult:
				t.Fatalf("vote did not wait for the group lock: %d", status)
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			case <-time.After(5 * time.Millisecond):
			}
		}
	}
	// Set the synthetic deadline only after the blocked transaction begins.
	// Cross it while still holding the lock, regardless of scheduling delays.
	var deadline time.Time
	if err = held.QueryRow(ctx, "UPDATE group_activities SET poll_closes_at=clock_timestamp()+interval '50 milliseconds' WHERE id=$1 AND conversation_id=$2 RETURNING poll_closes_at", waiting, room).Scan(&deadline); err != nil {
		t.Fatal(err)
	}
	if !started.Before(deadline) {
		t.Fatal("queued transaction did not start before the deadline")
	}
	timer := time.NewTimer(time.Until(deadline) + time.Millisecond)
	defer timer.Stop()
	select {
	case <-timer.C:
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	var expired bool
	if err = held.QueryRow(ctx, "SELECT clock_timestamp() > $1", deadline).Scan(&expired); err != nil || !expired || !time.Now().After(deadline) {
		t.Fatalf("deadline has not passed before release: %v %v", expired, err)
	}
	if err = held.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case status := <-waitingResult:
		if status != 409 {
			t.Fatalf("queued vote after deadline: %d", status)
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	if a := load(2, waiting); !a.Closed || !slices.Equal(a.Counts, []int{0, 0}) || len(a.MyVotes) != 0 || a.MyVote != nil {
		t.Fatalf("rejected vote changed poll: %+v", a)
	}
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM group_activity_votes WHERE activity_id=$1)+(SELECT count(*) FROM group_activity_events WHERE activity_id=$1 AND kind IN ('voted','vote_changed'))+(SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND kind='group_vote')`, waiting).Scan(&count); err != nil || count != 0 {
		t.Fatalf("rejected vote persisted effects: %d %v", count, err)
	}
	for i := 0; i < 7; i++ {
		call(2, "POST", path(legacy, "options"), fmt.Sprintf(`{"option":"Extra %d"}`, i), 200)
	}
	// Two members must contend for the last option, not merely arrive sequentially.
	beforeQuota := load(2, legacy)
	barrier, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer barrier.Rollback(context.Background())
	if err = barrier.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if _, err = barrier.Exec(ctx, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", room); err != nil {
		t.Fatal(err)
	}
	var winner []string
	withEvents(true, func() {
		responses := make(chan *httptest.ResponseRecorder, 2)
		for i := 2; i < 4; i++ {
			go func(actor int) {
				responses <- request(actor, "POST", path(legacy, "options"), fmt.Sprintf(`{"option":"Last %d"}`, actor))
			}(i)
		}
		for {
			select {
			case w := <-responses:
				t.Fatalf("option request bypassed group lock: %d", w.Code)
			default:
			}
			var waiters, direct int
			if err = db.QueryRow(ctx, `SELECT count(*),count(*) FILTER (WHERE $1::int=ANY(pg_blocking_pids(pid)))
 FROM pg_stat_activity WHERE query='SELECT id FROM conversations WHERE id=$1 AND type=''group'' FOR UPDATE' AND cardinality(pg_blocking_pids(pid))>0`, holder).Scan(&waiters, &direct); err != nil {
				t.Fatal(err)
			}
			if waiters == 2 && direct >= 1 {
				break
			}
			select {
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			case <-time.After(5 * time.Millisecond):
			}
		}
		if err = barrier.Commit(ctx); err != nil {
			t.Fatal(err)
		}
		success, rejected := 0, 0
		for range 2 {
			select {
			case w := <-responses:
				switch w.Code {
				case 200:
					success++
					var reply struct {
						ActivityID int64
						Options    []string
					}
					if json.Unmarshal(w.Body.Bytes(), &reply) != nil || reply.ActivityID != legacy {
						t.Fatal("invalid last option response")
					}
					winner = reply.Options
				case 409:
					rejected++
				default:
					t.Fatalf("last option race: %d", w.Code)
				}
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			}
		}
		if success != 1 || rejected != 1 {
			t.Fatalf("last option race success=%d rejected=%d", success, rejected)
		}
	})
	if len(beforeQuota.Options) != 9 || len(winner) != 10 || !slices.Equal(winner[:9], beforeQuota.Options) || (winner[9] != "Last 2" && winner[9] != "Last 3") {
		t.Fatal("last option race lost or duplicated options")
	}
	afterQuota := snapshot()
	withEvents(false, func() { call(2, "POST", path(legacy, "options"), `{"option":"Overflow"}`, 409) })
	if snapshot() != afterQuota {
		t.Fatal("overflow changed durable poll state")
	}
	for i := range ids {
		a := load(i, legacy)
		if !slices.Equal(a.Options, winner) || !slices.Equal(a.Counts, append(beforeQuota.Counts, 0)) {
			t.Fatal("last option race changed existing votes", i)
		}
		if i == 2 && (a.MyVote == nil || *a.MyVote != 1 || !slices.Equal(a.MyVotes, []int{1})) {
			t.Fatal("last option race lost legacy selection")
		}
	}
	// A queued vote must recheck membership after a revocation commits.
	private := create(`{"kind":"poll","title":"Revocation","options":["A","B"],"anonymous":true}`)
	withEvents(true, func() { call(2, "POST", path(private, "vote"), `{"optionIndex":0}`, 200) })
	beforeRevoke := snapshot()
	revoke, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer revoke.Rollback(context.Background())
	if err = revoke.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if _, err = revoke.Exec(ctx, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", room); err != nil {
		t.Fatal(err)
	}
	if tag, err := revoke.Exec(ctx, "DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[3]); err != nil || tag.RowsAffected() != 1 {
		t.Fatal("fixture revoke failed", tag, err)
	}
	withEvents(false, func() {
		result := make(chan int, 1)
		go func() { result <- request(3, "POST", path(private, "vote"), `{"optionIndex":1}`).Code }()
		for {
			var blocked bool
			if err = db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE $1::int=ANY(pg_blocking_pids(pid))
 AND query='SELECT id FROM conversations WHERE id=$1 AND type=''group'' FOR SHARE')`, holder).Scan(&blocked); err != nil {
				t.Fatal(err)
			}
			if blocked {
				break
			}
			select {
			case status := <-result:
				t.Fatalf("vote bypassed membership lock: %d", status)
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			case <-time.After(5 * time.Millisecond):
			}
		}
		if err = revoke.Commit(ctx); err != nil {
			t.Fatal(err)
		}
		select {
		case status := <-result:
			if status != 403 {
				t.Fatalf("revoked vote returned %d", status)
			}
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		}
		call(3, "GET", base, "", 403)
		call(3, "POST", path(private, "vote"), `{"optionIndex":1}`, 403)
	})
	if snapshot() != beforeRevoke {
		t.Fatal("revoked vote changed durable poll rows")
	}
	for i := 0; i < 3; i++ {
		a := load(i, private)
		if !slices.Equal(a.Counts, []int{1, 0}) {
			t.Fatal("revoked vote changed remaining member projection", i)
		}
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, ids[3])
	withEvents(true, func() { call(3, "POST", path(private, "vote"), `{"optionIndex":1}`, 200) })
	afterRetry := snapshot()
	withEvents(false, func() {
		var response struct{ Changed bool }
		if err := json.Unmarshal(call(3, "POST", path(private, "vote"), `{"optionIndex":1}`, 200), &response); err != nil || response.Changed {
			t.Fatal("duplicate vote result", response, err)
		}
	})
	if snapshot() != afterRetry {
		t.Fatal("duplicate vote changed durable poll rows")
	}
	for i := range ids {
		a := load(i, private)
		if !slices.Equal(a.Counts, []int{1, 1}) {
			t.Fatal("restored vote incorrect", i)
		}
		if i < 2 && (a.MyVote != nil || len(a.MyVotes) != 0) || i >= 2 && (a.MyVote == nil || *a.MyVote != i-2 || !slices.Equal(a.MyVotes, []int{i - 2})) {
			t.Fatal("restored vote projection incorrect", i)
		}
	}
	if err = db.QueryRow(ctx, `SELECT (SELECT count(*) FROM group_activity_events WHERE activity_id=$1 AND kind IN ('voted','vote_changed'))+(SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND kind='group_vote')`, private).Scan(&count); err != nil || count != 0 {
		t.Fatal("anonymous restored vote exposed identity", count, err)
	}

	t.Run("poll_unicode_option_capacity", func(t *testing.T) {
		title := strings.Repeat("旅🌍", 100)
		options := make([]string, 10)
		for i := range options {
			options[i] = fmt.Sprintf("%02d", i+1) + strings.Repeat("旅🌍", 59)
		}
		encode := func(name string, choices []string) string {
			t.Helper()
			b, err := json.Marshal(newGroupActivity{Kind: "poll", Title: name, Options: choices, MultipleChoice: true, Anonymous: true})
			if err != nil {
				t.Fatal(err)
			}
			return string(b)
		}
		before := snapshot()
		longOption := slices.Clone(options)
		longOption[0] += "旅"
		duplicate := slices.Clone(options)
		duplicate[9] = "  " + duplicate[0] + " "
		for _, invalid := range []string{
			encode(title+"旅", options), encode(title, longOption),
			encode(title, append(slices.Clone(options), "extra")), encode(title, options[:1]), encode(title, duplicate),
		} {
			withEvents(false, func() { call(0, "POST", base, invalid, 400) })
			if snapshot() != before {
				t.Fatal("invalid poll changed durable rows")
			}
		}
		padded := slices.Clone(options)
		for i := range padded {
			padded[i] = " " + padded[i] + " "
		}
		// Creation publishes group activity and feed-notification updates;
		// the existing group-event-only helper is appropriate for votes on
		// anonymous polls, not creation. Assert durable creation fanout.
		id := create(encode(" "+title+" ", padded))
		var created, notices int
		if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM group_activity_events WHERE activity_id=$1 AND kind='created'),
 (SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND kind='group_activity')`, id).Scan(&created, &notices); err != nil || created != 1 || notices != 3 {
			t.Fatalf("poll creation event/notifications: %d/%d %v", created, notices, err)
		}
		check := func(voted bool) {
			t.Helper()
			counts := make([]int, 10)
			if voted {
				counts[0], counts[4], counts[9] = 1, 1, 1
			}
			for actor := range ids {
				a := load(actor, id)
				if a.Title != title || !a.MultipleChoice || !a.Anonymous || a.Closed || !slices.Equal(a.Options, options) || !slices.Equal(a.Counts, counts) {
					t.Fatalf("actor %d poll option projection mismatch", actor)
				}
				var selected []int
				if voted && actor == 2 {
					selected = []int{0, 4, 9}
				}
				if !slices.Equal(a.MyVotes, selected) {
					t.Fatalf("actor %d poll selection mismatch", actor)
				}
			}
		}
		check(false)
		withEvents(true, func() { call(2, "POST", path(id, "vote"), `{"optionIndices":[9,0,4]}`, 200) })
		check(true)
		state := snapshot()
		withEvents(false, func() { call(2, "POST", path(id, "vote"), `{"optionIndices":[0,4,9]}`, 200) })
		if snapshot() != state {
			t.Fatal("replayed vote changed saved poll")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		check(true)
		if snapshot() != state {
			t.Fatal("migration replay changed full poll")
		}
	})

	t.Run("note_unicode_boundaries_and_pin_retention", func(t *testing.T) {
		encode := func(title, body string) string {
			t.Helper()
			b, err := json.Marshal(newGroupActivity{Kind: "note", Title: title, Body: body})
			if err != nil {
				t.Fatal(err)
			}
			return string(b)
		}
		title := strings.Repeat("旅", 200)
		body := strings.Repeat("à", 4998) + "\n旅"
		before := snapshot()
		for _, invalid := range []string{
			encode(title+"日", body),
			encode(title, body+"X"),
			encode("Note", " \t "),
		} {
			withEvents(false, func() { call(0, "POST", base, invalid, 400) })
			if snapshot() != before {
				t.Fatal("rejected note changed stored activities")
			}
		}
		maxNote := create(encode(" "+title+" ", " "+body+" "))
		defaultNote := create(encode(" ", "  Khởi hành 09:30 🌍  "))
		checkNotes := func(pinned bool) {
			t.Helper()
			for _, actor := range []int{0, 1, 2, 3} {
				for _, want := range []struct {
					id          int64
					title, body string
					pin         bool
				}{
					{maxNote, title, body, pinned}, {defaultNote, "Ghi chú", "Khởi hành 09:30 🌍", false},
				} {
					a := load(actor, want.id)
					if a.Kind != "note" || a.Title != want.title || a.Body != want.body || (a.PinnedAt != nil) != want.pin ||
						a.ScheduledAt != nil || a.RemindBeforeMinutes != 0 || len(a.Options) != 0 || len(a.Counts) != 0 || len(a.MyVotes) != 0 || a.MyVote != nil || a.CreatorName != names[0] {
						t.Fatalf("actor %d changed note %d metadata", actor, want.id)
					}
				}
			}
		}
		checkNotes(false)
		for _, id := range []int64{maxNote, defaultNote} {
			var created, notifications int
			if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM group_activity_events WHERE activity_id=$1 AND kind='created'),
 (SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND kind='group_activity')`, id).Scan(&created, &notifications); err != nil || created != 1 || notifications != 3 {
				t.Fatalf("note %d creation notifications: %d/%d %v", id, created, notifications, err)
			}
		}
		state := snapshot()
		pin := path(maxNote, "pin")
		withEvents(true, func() { call(1, "PUT", pin, "", 200) })
		checkNotes(true)
		pinnedState := snapshot()
		withEvents(false, func() { call(0, "PUT", pin, "", 200) })
		if snapshot() != pinnedState {
			t.Fatal("replayed pin changed note")
		}
		withEvents(true, func() { call(0, "DELETE", pin, "", 200) })
		checkNotes(false)
		if snapshot() != state {
			t.Fatal("pin/unpin changed saved note content or events")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		checkNotes(false)
		if snapshot() != state {
			t.Fatal("migration changed notes")
		}
	})
}
