package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestTravelSocialIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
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
