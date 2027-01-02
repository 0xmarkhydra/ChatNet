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

func TestTravelFriendNamesQuery(t *testing.T) {
	r := httptest.NewRequest(http.MethodGet, "/me/social?friends=Alice%2C+BOB%2C+Alice&friends=ignored", nil)
	if got, want := travelFriendNames(r), []string{"alice", "bob", "alice"}; !slices.Equal(got, want) {
		t.Fatalf("names=%q want %q", got, want)
	}
}

func TestTravelPollDraftErrors(t *testing.T) {
	srv := &server{}
	handler := authx.Middleware("travel-poll-unit", http.HandlerFunc(srv.travelPollWrite))
	token, err := authx.Sign("travel-poll-unit", 1, "test", "Test")
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ body, want string }{
		{`{"places":[" A ","a"],"days":0}`, "invalid poll places"},
		{`{"places":["A"],"days":3}`, "invalid poll"},
		{`{"places":["A","B"],"days":15}`, "invalid poll"},
		{`{"places":["A","B","C","D",""],"days":3}`, "invalid poll places"},
	} {
		req := httptest.NewRequest(http.MethodPut, "/me/social/poll", strings.NewReader(tc.body))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		var body map[string]string
		if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != 400 || body["error"] != tc.want {
			t.Fatalf("status=%d body=%s want 400 %q, decode=%v", rec.Code, rec.Body.String(), tc.want, err)
		}
	}
}

func TestTravelSocialIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(uri)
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
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	// owner, friend (also a friend of guest), guest (not a friend of owner)
	const owner, friend, guest = 0, 1, 2
	stamp := time.Now().UnixNano()
	names, ids := make([]string, 3), make([]int64, 3)
	for i, role := range []string{"owner", "friend", "guest"} {
		names[i] = fmt.Sprintf("social_%d_%s", stamp, role)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$3) RETURNING id`, names[i]+"@example.invalid", names[i], role).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	}
	for _, other := range []int{owner, guest} {
		exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')`, ids[friend], ids[other])
	}

	srv := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /me/social", srv.travelSocialRead)
	mux.HandleFunc("PUT /me/social/join-requests/{id}/{username}", srv.travelJoinAnswer)
	mux.HandleFunc("PUT /me/social/poll", srv.travelPollWrite)
	mux.HandleFunc("DELETE /me/social/poll", srv.travelPollWrite)
	mux.HandleFunc("PUT /me/social/draft", srv.travelPollDecide)
	mux.HandleFunc("GET /passports/{username}/social", srv.travelSocialRead)
	mux.HandleFunc("PUT /passports/{username}/social/join", srv.travelJoinWrite)
	mux.HandleFunc("PUT /passports/{username}/social/vote", srv.travelPollVote)
	mux.HandleFunc("PUT /me/trips/{id}", srv.putTravelTrip)
	handler := authx.Middleware("travel-test", mux)
	call := func(actor int, method, path, body string, status int) travelSocial {
		t.Helper()
		token, err := authx.Sign("travel-test", ids[actor], names[actor], names[actor])
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s: expected %d got %d: %s", method, path, status, rec.Code, rec.Body.String())
		}
		var out travelSocial
		if status == 200 {
			if err = json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
				t.Fatal(err)
			}
		}
		return out
	}
	visit := "/passports/" + names[owner] + "/social"

	t.Run("join commit recovery", func(t *testing.T) {
		addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
		if addr == "" {
			t.Skip("isolated Redis required for session and invalidation recovery")
		}
		c, stop := context.WithTimeout(context.Background(), 30*time.Second)
		defer stop()
		rdb := redis.NewClient(&redis.Options{Addr: addr})
		t.Cleanup(func() { rdb.Close() })
		if e := rdb.Ping(c).Err(); e != nil {
			t.Fatal(e)
		}
		sqlExec := func(q string, args ...any) {
			t.Helper()
			if _, e := db.Exec(c, q, args...); e != nil {
				t.Fatal(e)
			}
		}
		const secret = "travel-join-recovery-fixture"
		var keys, sessionIDs []string
		startBucket := time.Now().Unix() / 60
		t.Cleanup(func() {
			clean, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
				for _, uid := range ids {
					for _, scope := range []string{"travel-social", "travel-join", "travel-member-write", "travel-poll", "travel-poll-vote"} {
						keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
					}
				}
			}
			if len(keys) > 0 {
				if e := rdb.Del(clean, keys...).Err(); e != nil {
					t.Error(e)
				}
			}
			if _, e := db.Exec(clean, "DELETE FROM auth_sessions WHERE session_id=ANY($1::uuid[])", sessionIDs); e != nil {
				t.Error(e)
			}
		})
		makeToken := func(actor int) string {
			t.Helper()
			sid := uuid.NewString()
			sessionKeys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[actor], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[actor], sid)}
			if n, e := rdb.Exists(c, sessionKeys...).Result(); e != nil || n != 0 {
				t.Fatalf("fixture session key collision %d: %v", n, e)
			}
			keys = append(keys, sessionKeys...)
			sessionIDs = append(sessionIDs, sid)
			sqlExec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[actor]+sid, ids[actor], sid)
			token, e := authx.Sign(secret, ids[actor], names[actor], names[actor], sid)
			if e != nil {
				t.Fatal(e)
			}
			return token
		}
		tokens := []string{makeToken(owner), makeToken(friend), makeToken(guest), makeToken(owner), makeToken(friend)}
		trip := uuid.NewString()
		sqlExec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared,current_trip,looking_for_companion) VALUES($1,$2::uuid,'Join recovery','Fixture',CURRENT_DATE,CURRENT_DATE+1,true,true,true)", ids[owner], trip)
		sqlExec("INSERT INTO travel_passport_settings(user_id,visibility) VALUES($1,'details')", ids[owner])
		t.Cleanup(func() {
			if _, e := db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[owner], trip); e != nil {
				t.Error(e)
			}
			if _, e := db.Exec(context.Background(), "DELETE FROM travel_passport_settings WHERE user_id=$1", ids[owner]); e != nil {
				t.Error(e)
			}
		})
		local := &server{db: db, redis: rdb, jwtSecret: secret}
		mux := http.NewServeMux()
		mux.HandleFunc("GET /me/social", local.travelSocialRead)
		mux.HandleFunc("PUT /me/social/join-requests/{id}/{username}", local.travelJoinAnswer)
		mux.HandleFunc("GET /passports/{username}/social", local.travelSocialRead)
		mux.HandleFunc("PUT /passports/{username}/social/join", local.travelJoinWrite)
		mux.HandleFunc("PUT /me/social/poll", local.travelPollWrite)
		mux.HandleFunc("DELETE /me/social/poll", local.travelPollWrite)
		mux.HandleFunc("PUT /me/social/draft", local.travelPollDecide)
		mux.HandleFunc("PUT /passports/{username}/social/vote", local.travelPollVote)
		t.Cleanup(func() {
			if _, e := db.Exec(context.Background(), "DELETE FROM travel_next_polls WHERE user_id=$1", ids[owner]); e != nil {
				t.Error(e)
			}
		})
		handler := authx.CachedSessionMiddleware(secret, db, rdb, mux)
		req := func(actor int, method, path, body string, status int) string {
			t.Helper()
			r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(c)
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
			w := httptest.NewRecorder()
			handler.ServeHTTP(w, r)
			if w.Code != status {
				t.Fatalf("actor %d %s %s got %d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
			}
			return w.Body.String()
		}
		visit := "/passports/" + names[owner] + "/social"
		askPath := visit + "/join"
		ask := fmt.Sprintf(`{"tripId":%q,"sent":true}`, trip)
		answerPath := "/me/social/join-requests/" + trip + "/" + names[guest]
		answer := func(actor int, status string, code int) {
			t.Helper()
			req(actor, "PUT", answerPath, fmt.Sprintf(`{"status":%q}`, status), code)
		}
		sub := rdb.Subscribe(c, authx.UserChannel(ids[owner]), authx.UserChannel(ids[friend]), authx.UserChannel(ids[guest]))
		defer sub.Close()
		for range ids {
			if _, e := sub.Receive(c); e != nil {
				t.Fatal(e)
			}
		}
		events := func(wanted ...int) {
			t.Helper()
			pending := map[string]bool{}
			for _, actor := range wanted {
				pending[authx.UserChannel(ids[actor])] = true
			}
			marker := "join-fixture-" + uuid.NewString()
			wait, cancel := context.WithTimeout(c, 3*time.Second)
			defer cancel()
			channel := authx.UserChannel(ids[owner])
			if n, e := rdb.Publish(wait, channel, marker).Result(); e != nil || n != 1 {
				t.Fatalf("join marker subscribers=%d: %v", n, e)
			}
			for {
				msg, e := sub.ReceiveMessage(wait)
				if e != nil {
					t.Fatal(e)
				}
				if msg.Channel == channel && msg.Payload == marker {
					break
				}
				if !pending[msg.Channel] || msg.Payload != `{"type":"travel.updated","conversationId":0,"travelScope":"resources"}` {
					t.Fatalf("incorrect join event: %v", msg)
				}
				delete(pending, msg.Channel)
			}
			if len(pending) != 0 {
				t.Fatal("missing join recipients", pending)
			}
		}
		snapshot := func() string {
			t.Helper()
			var out string
			if e := db.QueryRow(c, `SELECT jsonb_build_object(
 'requests',(SELECT jsonb_agg(to_jsonb(j) ORDER BY requester_id) FROM travel_trip_join_requests j WHERE user_id=$1 AND trip_id=$2::uuid),
 'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY member_id) FROM travel_trip_members m WHERE user_id=$1 AND trip_id=$2::uuid))::text`, ids[owner], trip).Scan(&out); e != nil {
				t.Fatal(e)
			}
			return out
		}
		views := func() []string {
			t.Helper()
			out := []string{req(owner, "GET", "/me/social", "", 200), req(3, "GET", "/me/social", "", 200), req(guest, "GET", visit, "", 200), req(friend, "GET", visit, "", 200), req(4, "GET", visit, "", 200)}
			if out[0] != out[1] || out[3] != out[4] {
				t.Fatal("account devices disagree")
			}
			return out
		}
		join := func(actor int, expected string) {
			t.Helper()
			var got travelSocial
			if json.Unmarshal([]byte(req(actor, "GET", visit, "", 200)), &got) != nil || got.Join != expected {
				t.Fatalf("join actor %d want %s got %s", actor, expected, got.Join)
			}
		}
		fault := func(table, event, predicate string, state func() string, attempt func()) {
			t.Helper()
			before, beforeViews := state(), views()
			ident := fmt.Sprintf("travel_join_commit_fixture_%d", ids[owner])
			sqlExec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture join commit fault'; END $$")
			defer sqlExec("DROP FUNCTION " + ident + "()")
			sqlExec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
			defer sqlExec("DROP TRIGGER " + ident + " ON " + table)
			attempt()
			if state() != before || !slices.Equal(views(), beforeViews) {
				t.Fatal("travel social fault changed durable rows or audience views")
			}
			events()
		}
		predicate := fmt.Sprintf("NEW.user_id=%d AND NEW.trip_id='%s'::uuid AND NEW.requester_id=%d", ids[owner], trip, ids[guest])
		fault("travel_trip_join_requests", "INSERT", predicate, snapshot, func() { req(guest, "PUT", askPath, ask, 503) })
		req(guest, "PUT", askPath, ask, 200)
		events(owner, guest)
		join(guest, "sent")
		join(friend, "none")
		fault("travel_trip_join_requests", "UPDATE", predicate, snapshot, func() { answer(owner, "later", 503) })
		answer(3, "later", 200)
		events(owner)
		join(guest, "sent")
		var delayed travelSocial
		if json.Unmarshal([]byte(req(3, "GET", "/me/social", "", 200)), &delayed) != nil || len(delayed.JoinRequests) != 1 || delayed.JoinRequests[0].Status != "later" {
			t.Fatal("owner-only deferred answer missing")
		}
		// A pending invitation predates acceptance. Undo must restore its exact row.
		sqlExec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,false)", ids[owner], trip, ids[guest])
		memberRow := func() string {
			t.Helper()
			var row string
			if e := db.QueryRow(c, "SELECT to_jsonb(m)::text FROM travel_trip_members m WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[owner], trip, ids[guest]).Scan(&row); e != nil {
				t.Fatal(e)
			}
			return row
		}
		priorMember := memberRow()
		fault("travel_trip_join_requests", "UPDATE", predicate, snapshot, func() { answer(owner, "accepted", 503) })
		answer(3, "accepted", 200)
		events(owner, guest)
		join(guest, "accepted")
		var prior *bool
		var accepted bool
		if e := db.QueryRow(c, "SELECT prior_accepted FROM travel_trip_join_requests WHERE user_id=$1 AND trip_id=$2::uuid AND requester_id=$3", ids[owner], trip, ids[guest]).Scan(&prior); e != nil || prior == nil || *prior {
			t.Fatal("prior pending membership lost", e)
		}
		if e := db.QueryRow(c, "SELECT accepted FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[owner], trip, ids[guest]).Scan(&accepted); e != nil || !accepted {
			t.Fatal("new accepted membership missing", e)
		}
		closed := snapshot()
		answer(owner, "accepted", 200)
		events()
		if snapshot() != closed {
			t.Fatal("duplicate acceptance changed durable rows")
		}
		fault("travel_trip_join_requests", "UPDATE", predicate, snapshot, func() { answer(owner, "pending", 503) })
		answer(3, "pending", 200)
		events(owner, guest)
		join(guest, "sent")
		if memberRow() != priorMember {
			t.Fatal("undo failed to restore exact previous invitation")
		}
		var reset bool
		if e := db.QueryRow(c, "SELECT status='pending' AND prior_accepted IS NULL AND answered_at IS NULL FROM travel_trip_join_requests WHERE user_id=$1 AND trip_id=$2::uuid AND requester_id=$3", ids[owner], trip, ids[guest]).Scan(&reset); e != nil || !reset {
			t.Fatal("undo request state incorrect", e)
		}
		withdraw := fmt.Sprintf(`{"tripId":%q,"sent":false}`, trip)
		fault("travel_trip_join_requests", "UPDATE", predicate, snapshot, func() { req(guest, "PUT", askPath, withdraw, 503) })
		req(guest, "PUT", askPath, withdraw, 200)
		events(owner, guest)
		join(guest, "none")
		join(friend, "none")
		if memberRow() != priorMember {
			t.Fatal("withdrawal removed independent pending invitation")
		}
		// Use the same genuine sessions and observer for the destination poll.
		pollPath, draftPath, votePath := "/me/social/poll", "/me/social/draft", visit+"/vote"
		create := `{"places":["Hà Giang","Quy Nhơn"],"days":3}`
		pollState := func() string {
			t.Helper()
			var rows string
			if e := db.QueryRow(c, `SELECT jsonb_build_object(
 'poll',(SELECT to_jsonb(p) FROM travel_next_polls p WHERE user_id=$1),
 'options',(SELECT jsonb_agg(to_jsonb(o) ORDER BY position,id) FROM travel_next_poll_options o WHERE user_id=$1),
 'votes',(SELECT jsonb_agg(to_jsonb(v) ORDER BY voter_id) FROM travel_next_poll_votes v WHERE user_id=$1))::text`, ids[owner]).Scan(&rows); e != nil {
				t.Fatal(e)
			}
			return rows
		}
		readPoll := func(actor int) *travelPoll {
			t.Helper()
			path := visit
			if actor == owner || actor == 3 {
				path = "/me/social"
			}
			var got travelSocial
			if json.Unmarshal([]byte(req(actor, "GET", path, "", 200)), &got) != nil {
				t.Fatal("poll response invalid")
			}
			return got.Poll
		}
		choice := func(option string) string { return fmt.Sprintf(`{"option":%q}`, option) }
		req(owner, "PUT", pollPath, create, 200)
		events(owner)
		poll := readPoll(3)
		if poll == nil || !poll.Open || len(poll.Options) != 2 {
			t.Fatal("initial poll missing")
		}
		firstID, secondID := poll.Options[0].ID, poll.Options[1].ID
		hidden := readPoll(friend)
		if hidden == nil || hidden.Options[0].Votes != nil || hidden.Options[1].Votes != nil || readPoll(guest) != nil {
			t.Fatal("poll results or visibility leaked")
		}
		req(friend, "PUT", votePath, choice(firstID), 200)
		events(owner)
		fault("travel_next_poll_votes", "UPDATE", fmt.Sprintf("NEW.user_id=%d AND NEW.voter_id=%d", ids[owner], ids[friend]), pollState, func() {
			req(friend, "PUT", votePath, choice(secondID), 503)
		})
		req(4, "PUT", votePath, choice(secondID), 200)
		events(owner)
		poll = readPoll(owner)
		if poll == nil || poll.Options[0].Votes == nil || poll.Options[1].Votes == nil || *poll.Options[0].Votes != 0 || *poll.Options[1].Votes != 1 {
			t.Fatal("vote switch did not move exactly one vote")
		}
		for _, actor := range []int{friend, 4} {
			p := readPoll(actor)
			if p == nil || p.MyVote == nil || *p.MyVote != secondID {
				t.Fatal("friend devices got different vote")
			}
		}
		req(guest, "PUT", votePath, choice(firstID), 404)
		events()
		fault("travel_next_polls", "UPDATE", fmt.Sprintf("NEW.user_id=%d", ids[owner]), pollState, func() {
			req(owner, "PUT", draftPath, choice(secondID), 503)
		})
		req(3, "PUT", draftPath, choice(secondID), 200)
		events(owner)
		poll = readPoll(owner)
		visible := readPoll(friend)
		if poll == nil || poll.Open || poll.Draft == nil || *poll.Draft != secondID || visible == nil || visible.Open || visible.Draft != nil || visible.Options[1].Votes == nil || *visible.Options[1].Votes != 1 || readPoll(guest) != nil {
			t.Fatal("closed poll draft privacy or vote lost")
		}
		req(friend, "PUT", votePath, choice(firstID), 409)
		events()
		fault("travel_next_poll_options", "INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.position=1", ids[owner]), pollState, func() {
			req(owner, "PUT", pollPath, `{"places":["Huế","Đà Lạt"],"days":4}`, 503)
		})
		req(3, "PUT", pollPath, `{"places":["Huế","Đà Lạt"],"days":4}`, 200)
		events(owner)
		poll = readPoll(owner)
		if poll == nil || !poll.Open || poll.Draft != nil || len(poll.Options) != 2 || poll.Options[0].ID == firstID || poll.Options[1].ID == secondID || poll.Options[0].Place != "Huế" || poll.Options[1].Place != "Đà Lạt" || poll.Options[0].Votes == nil || poll.Options[1].Votes == nil || *poll.Options[0].Votes != 0 || *poll.Options[1].Votes != 0 {
			t.Fatal("replacement poll retained old identifiers or votes")
		}
		hidden = readPoll(friend)
		if hidden == nil || hidden.MyVote != nil || hidden.Options[0].Votes != nil || hidden.Options[1].Votes != nil {
			t.Fatal("replacement leaked previous vote or count")
		}
		replacedState := pollState()
		req(friend, "PUT", votePath, choice(secondID), 404)
		events()
		if pollState() != replacedState {
			t.Fatal("stale option changed replacement poll")
		}
		req(4, "PUT", votePath, choice(poll.Options[0].ID), 200)
		events(owner)
		fault("travel_next_polls", "DELETE", fmt.Sprintf("OLD.user_id=%d", ids[owner]), pollState, func() {
			req(owner, "DELETE", pollPath, "", 503)
		})
		req(3, "DELETE", pollPath, "", 200)
		events(owner)
		for actor := range tokens {
			if readPoll(actor) != nil {
				t.Fatal("poll remained after delete")
			}
		}
		var remaining int
		if e := db.QueryRow(c, `SELECT (SELECT count(*) FROM travel_next_polls WHERE user_id=$1)+(SELECT count(*) FROM travel_next_poll_options WHERE user_id=$1)+(SELECT count(*) FROM travel_next_poll_votes WHERE user_id=$1)`, ids[owner]).Scan(&remaining); e != nil || remaining != 0 {
			t.Fatal("poll cascade left rows", remaining, e)
		}
	})
	t.Run("join requests", func(t *testing.T) {
		trip := "65089e8a-3990-47b4-a044-6683992ec722"
		today := time.Now().UTC().Format("2006-01-02")
		saveTrip := func(looking bool) {
			call(owner, "PUT", "/me/trips/"+trip, fmt.Sprintf(`{"title":"Trip","destination":"Huế","startDate":%q,"endDate":%q,"shared":true,"current":true,"lookingForCompanion":%t}`, today, today, looking), 200)
		}
		saveTrip(true)
		ask, cancelAsk := fmt.Sprintf(`{"tripId":%q,"sent":true}`, trip), fmt.Sprintf(`{"tripId":%q,"sent":false}`, trip)
		answer := func(status string, code int) travelSocial {
			t.Helper()
			return call(owner, "PUT", "/me/social/join-requests/"+trip+"/"+names[guest], fmt.Sprintf(`{"status":%q}`, status), code)
		}
		member := func() bool {
			t.Helper()
			var ok bool
			if err := db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_trip_members WHERE user_id=$1 AND member_id=$2 AND accepted)`, ids[owner], ids[guest]).Scan(&ok); err != nil {
				t.Fatal(err)
			}
			return ok
		}
		// The default passport hides trip details, so the trip cannot be joined either.
		call(guest, "PUT", visit+"/join", ask, 409)
		exec(`INSERT INTO travel_passport_settings(user_id,visibility) VALUES($1,'details') ON CONFLICT(user_id) DO UPDATE SET visibility='details'`, ids[owner])
		saveTrip(false)
		call(guest, "PUT", visit+"/join", ask, 409)
		saveTrip(true)
		call(owner, "PUT", visit+"/join", ask, 409)
		answer("accepted", 404)

		if got := call(guest, "PUT", visit+"/join", ask, 200); got.Join != "sent" || len(got.JoinRequests) != 0 {
			t.Fatalf("unexpected visitor view: %+v", got)
		}
		call(guest, "PUT", visit+"/join", ask, 200)
		got := call(owner, "GET", "/me/social", "", 200)
		if len(got.JoinRequests) != 1 || got.JoinRequests[0].Status != "pending" || got.JoinRequests[0].MutualFriend != "friend" || got.JoinRequests[0].TripTitle != "Trip" {
			t.Fatalf("unexpected requests: %+v", got.JoinRequests)
		}
		answer("later", 200)
		if got := call(guest, "GET", visit, "", 200); got.Join != "sent" {
			t.Fatalf("a deferred answer leaked to the requester: %s", got.Join)
		}
		exec(`UPDATE travel_trip_join_requests SET answered_at=NOW()-interval '2 days' WHERE user_id=$1`, ids[owner])
		if got := call(owner, "GET", "/me/social", "", 200); got.JoinRequests[0].Status != "pending" {
			t.Fatal("a deferred request did not return")
		}
		if answer("accepted", 200); !member() {
			t.Fatal("accepting did not add the member")
		}
		if got := call(guest, "PUT", visit+"/join", cancelAsk, 200); got.Join != "accepted" || !member() {
			t.Fatal("cancelling a request removed an accepted member")
		}
		if got := call(friend, "GET", "/me/social?friends="+names[guest]+","+names[owner], "", 200); len(got.Companions) != 2 || got.Companions[0].Trips != 0 || got.Companions[1].At != "Huế" {
			t.Fatalf("unexpected companions: %+v", got.Companions)
		}
		if got := call(guest, "GET", "/me/social?friends="+names[owner], "", 200); len(got.Companions) != 0 {
			t.Fatal("trip data returned for someone who is not a friend")
		}
		if answer("pending", 200); member() {
			t.Fatal("undo kept the member")
		}
		answer("later", 200)
		if got := call(guest, "PUT", visit+"/join", cancelAsk, 200); got.Join != "none" {
			t.Fatal("request was not withdrawn")
		}
		if got := call(owner, "GET", "/me/social", "", 200); len(got.JoinRequests) != 0 {
			t.Fatal("withdrawn request still listed")
		}
		answer("accepted", 404)
		call(guest, "PUT", visit+"/join", ask, 200)
		if got := call(owner, "GET", "/me/social", "", 200); got.JoinRequests[0].Status != "later" {
			t.Fatal("asking again bypassed the deferral")
		}
		// Accept then undo must restore an invitation or membership that already existed.
		for _, prior := range []bool{false, true} {
			exec(`INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2,$3,$4) ON CONFLICT(user_id,trip_id,member_id) DO UPDATE SET accepted=$4`, ids[owner], trip, ids[guest], prior)
			if got := call(owner, "GET", "/me/social", "", 200); prior && len(got.JoinRequests) != 0 {
				t.Fatal("request from a member still listed")
			}
			answer("accepted", 200)
			answer("accepted", 200)
			if !member() {
				t.Fatal("accepting did not add the member")
			}
			answer("pending", 200)
			var kept bool
			if err := db.QueryRow(ctx, `SELECT accepted FROM travel_trip_members WHERE user_id=$1 AND member_id=$2`, ids[owner], ids[guest]).Scan(&kept); err != nil || kept != prior {
				t.Fatalf("undo did not restore accepted=%t: %t %v", prior, kept, err)
			}
		}
		exec(`DELETE FROM travel_trip_members WHERE user_id=$1`, ids[owner])
		answer("accepted", 200)
		exec(`UPDATE travel_trip_join_requests SET answered_at=NOW()-interval '2 hours' WHERE user_id=$1`, ids[owner])
		answer("pending", 404)
		exec(`DELETE FROM travel_trip_members WHERE user_id=$1`, ids[owner])
		if got := call(guest, "PUT", visit+"/join", ask, 200); got.Join != "sent" {
			t.Fatal("a former member could not ask again")
		}
		exec(`WITH extra AS (INSERT INTO users(email,username,password_hash,display_name) SELECT $3||n||'@example.invalid',$3||n,'test','extra' FROM generate_series(1,50) n RETURNING id)
 INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) SELECT $1,$2,id,true FROM extra`, ids[owner], trip, names[guest]+"_")
		defer exec(`DELETE FROM users WHERE username LIKE $1`, names[guest]+"\\_%")
		answer("accepted", 409)
		exec(`DELETE FROM travel_trip_members WHERE user_id=$1`, ids[owner])
		exec(`UPDATE travel_trips SET start_date=CURRENT_DATE-3,end_date=CURRENT_DATE-2 WHERE user_id=$1`, ids[owner])
		call(guest, "PUT", visit+"/join", ask, 409)
		exec(`UPDATE travel_trips SET start_date=CURRENT_DATE-1,end_date=CURRENT_DATE+1 WHERE user_id=$1`, ids[owner])
		exec(`INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2,$3,true)`, ids[owner], trip, ids[friend])
		if got := call(friend, "GET", "/me/social?friends="+names[owner], "", 200); got.Companions[0].Trips != 1 {
			t.Fatalf("shared trip not counted: %+v", got.Companions)
		}
		call(guest, "PUT", visit+"/join", ask, 200)
		exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[owner], ids[guest])
		defer exec(`DELETE FROM user_blocks WHERE blocker_id=$1`, ids[owner])
		if got := call(owner, "GET", "/me/social", "", 200); len(got.JoinRequests) != 0 {
			t.Fatal("blocked requester still listed")
		}
		answer("accepted", 404)
		call(guest, "GET", visit, "", 404)
		call(guest, "PUT", visit+"/join", ask, 409)
	})

	t.Run("poll", func(t *testing.T) {
		create := `{"places":["Hà Giang"," Quy Nhơn "],"days":3}`
		for _, bad := range []string{`{"places":["A"],"days":3}`, `{"places":["A","a"],"days":3}`, `{"places":["A",""],"days":3}`, `{"places":["A","B"],"days":0}`, `{"places":["A","B","C","D","E"],"days":3}`} {
			call(owner, "PUT", "/me/social/poll", bad, 400)
		}
		poll := call(owner, "PUT", "/me/social/poll", create, 200).Poll
		if poll == nil || !poll.Open || len(poll.Options) != 2 || poll.Options[1].Place != "Quy Nhơn" || poll.Options[0].Votes == nil {
			t.Fatalf("unexpected poll: %+v", poll)
		}
		call(owner, "PUT", "/me/social/poll", create, 409)
		first := fmt.Sprintf(`{"option":%q}`, poll.Options[0].ID)
		second := fmt.Sprintf(`{"option":%q}`, poll.Options[1].ID)
		if got := call(guest, "GET", visit, "", 200); got.Poll != nil {
			t.Fatal("poll shown to someone who is not a friend")
		}
		call(guest, "PUT", visit+"/vote", first, 404)
		call(owner, "PUT", visit+"/vote", first, 404)
		if got := call(friend, "GET", visit, "", 200); got.Poll == nil || got.Poll.Options[0].Votes != nil {
			t.Fatal("results must stay hidden before voting")
		}
		call(friend, "PUT", visit+"/vote", first, 200)
		call(friend, "PUT", visit+"/vote", `{}`, 400)
		if got := call(friend, "PUT", visit+"/vote", second, 200).Poll; *got.Options[0].Votes != 0 || *got.Options[1].Votes != 1 || *got.MyVote != poll.Options[1].ID {
			t.Fatalf("vote was not moved: %+v", got)
		}
		call(friend, "PUT", visit+"/vote", `{"option":"65089e8a-3990-47b4-a044-6683992ec722"}`, 404)
		if got := call(owner, "PUT", "/me/social/draft", second, 200).Poll; got.Open || got.Draft == nil {
			t.Fatalf("draft not saved: %+v", got)
		}
		if got := call(friend, "GET", visit, "", 200).Poll; got.Open || got.Draft != nil {
			t.Fatal("the draft is private to the owner")
		}
		call(friend, "PUT", visit+"/vote", first, 409)
		call(owner, "PUT", "/me/social/draft", `{"option":null}`, 200)
		if got := call(friend, "PUT", visit+"/vote", `{"option":null}`, 200).Poll; got.MyVote != nil || got.Options[0].Votes != nil {
			t.Fatal("vote was not cleared")
		}
		exec(`UPDATE travel_passport_settings SET visibility='private' WHERE user_id=$1`, ids[owner])
		if got := call(friend, "GET", visit, "", 200); got.Poll != nil {
			t.Fatal("poll visible on a private passport")
		}
		exec(`UPDATE travel_next_polls SET ends_at=NOW()-interval '1 minute' WHERE user_id=$1`, ids[owner])
		call(owner, "PUT", "/me/social/poll", create, 200)
		if got := call(owner, "DELETE", "/me/social/poll", "", 200); got.Poll != nil {
			t.Fatal("poll was not deleted")
		}
	})
}
