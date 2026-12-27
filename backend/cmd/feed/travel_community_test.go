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

func TestTravelCommunityValidation(t *testing.T) {
	base := hubInput{Kind: "question", Title: "Ask", Body: "Travel question", PlaceID: "vn-01", TopicKey: "hỏi đáp"}
	if !base.valid() {
		t.Fatal("valid question rejected")
	}
	for _, v := range []hubInput{
		{Kind: "question", Title: "x", Body: "x", PlaceID: "vn-01", TopicKey: "du lịch", Capacity: 1},
		{Kind: "event", Title: "x", Body: "x", PlaceID: "vn-01", TopicKey: "du lịch", Start: "2000-01-01", End: "2000-01-02", Capacity: 1},
		{Kind: "question", Title: "x", Body: "x", PlaceID: "vn-01", TopicKey: "du lịch", TripID: "not-uuid"},
		{Kind: "question", Title: "x", Body: "x", PlaceID: "vn-01", TopicKey: "du lịch", Start: "2027-01-01"},
	} {
		if v.valid() {
			t.Fatalf("invalid entry accepted: %+v", v)
		}
	}
}

func TestTravelCommunityIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal("migration replay", err)
	}
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	names := make([]string, 3)
	const secret = "community-test"
	for i := range ids {
		names[i] = fmt.Sprintf("hub_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	srv := &server{db: db}
	mux := http.NewServeMux()
	for route, h := range srv.travelCommunityRoutes() {
		mux.HandleFunc(route, h)
	}
	mux.HandleFunc("POST /api/feed/reports", srv.reportFeed)
	mux.HandleFunc("GET /api/feed/moderation/reports", srv.listModerationReports)
	mux.HandleFunc("PATCH /api/feed/moderation/reports/{id}", srv.reviewModerationReport)
	handler := authx.Middleware(secret, mux)
	request := func(actor int, method, path string, body any, status int) string {
		t.Helper()
		raw := ""
		if body != nil {
			b, e := json.Marshal(body)
			if e != nil {
				t.Fatal(e)
			}
			raw = string(b)
		}
		req := httptest.NewRequest(method, path, strings.NewReader(raw))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s actor %d got %d want %d: %s", method, path, actor, rec.Code, status, rec.Body.String())
		}
		return rec.Body.String()
	}
	parseID := func(t *testing.T, raw string) int64 {
		t.Helper()
		var v struct{ ID int64 }
		if json.Unmarshal([]byte(raw), &v) != nil || v.ID < 1 {
			t.Fatal("invalid id", raw)
		}
		return v.ID
	}
	path := func(id int64) string { return fmt.Sprintf("%s/entry/%d", hubBase, id) }
	list := hubBase + "/entries"
	today := time.Now().UTC().AddDate(0, 0, 2).Format("2006-01-02")
	end := time.Now().UTC().AddDate(0, 0, 4).Format("2006-01-02")
	t.Run("consent_and_roster_commit_recovery", func(t *testing.T) {
		addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
		if addr == "" {
			t.Skip("isolated Redis required for session and invalidation recovery")
		}
		if !strings.HasPrefix(db.Config().ConnConfig.Database, "test_") {
			t.Fatal("disposable test database required")
		}
		c, stop := context.WithTimeout(context.Background(), 45*time.Second)
		defer stop()
		rdb := redis.NewClient(&redis.Options{Addr: addr})
		t.Cleanup(func() { rdb.Close() })
		if e := rdb.Ping(c).Err(); e != nil {
			t.Fatal(e)
		}
		exec := func(q string, args ...any) {
			t.Helper()
			if _, e := db.Exec(c, q, args...); e != nil {
				t.Fatal(e)
			}
		}
		trip, client, independentClient := uuid.NewString(), uuid.NewString(), uuid.NewString()
		var keys, sessions []string
		start := time.Now().Unix()
		t.Cleanup(func() {
			clean, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			for _, row := range []struct {
				q    string
				args []any
			}{
				{"DELETE FROM travel_hub_entries WHERE owner_id=$1 AND client_id IN ($2::uuid,$3::uuid)", []any{ids[0], client, independentClient}},
				{"DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", []any{ids[0], trip}},
				{"DELETE FROM travel_passport_settings WHERE user_id=$1", []any{ids[0]}},
				{"DELETE FROM auth_sessions WHERE session_id=ANY($1::uuid[])", []any{sessions}},
			} {
				if _, e := db.Exec(clean, row.q, row.args...); e != nil {
					t.Error(e)
				}
			}
			for _, uid := range ids {
				for _, scope := range []string{"hub-read", "hub-edit", "hub-join", "hub-member", "travel-settings", "travel-trip"} {
					for bucket := start / 60; bucket <= time.Now().Unix()/60; bucket++ {
						keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
					}
				}
				for bucket := start / 3600; bucket <= time.Now().Unix()/3600; bucket++ {
					keys = append(keys, fmt.Sprintf("chatnet:rate:feed:hub-create:%d:%d", bucket, uid))
				}
			}
			if e := rdb.Del(clean, keys...).Err(); e != nil {
				t.Error(e)
			}
		})
		realTokens := make([]string, 4)
		for i, actor := range []int{0, 1, 2, 0} {
			sid := uuid.NewString()
			sessionKeys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[actor], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[actor], sid)}
			if n, e := rdb.Exists(c, sessionKeys...).Result(); e != nil || n != 0 {
				t.Fatalf("session key collision %d: %v", n, e)
			}
			keys = append(keys, sessionKeys...)
			sessions = append(sessions, sid)
			exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[actor]+sid, ids[actor], sid)
			var e error
			realTokens[i], e = authx.Sign(secret, ids[actor], names[actor], names[actor], sid)
			if e != nil {
				t.Fatal(e)
			}
		}
		local := &server{db: db, redis: rdb, jwtSecret: secret}
		m := http.NewServeMux()
		local.mountTravelCommunity(m)
		m.Handle("PUT /api/feed/travel/me/settings", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(local.updateTravelVisibility)))
		m.Handle("PUT /api/feed/travel/me/trips/{id}", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(local.putTravelTrip)))
		req := func(actor int, method, url string, body any, status int) string {
			t.Helper()
			raw := ""
			if body != nil {
				b, e := json.Marshal(body)
				if e != nil {
					t.Fatal(e)
				}
				raw = string(b)
			}
			r := httptest.NewRequest(method, url, strings.NewReader(raw)).WithContext(c)
			r.Header.Set("Authorization", "Bearer "+realTokens[actor])
			w := httptest.NewRecorder()
			m.ServeHTTP(w, r)
			if w.Code != status {
				t.Fatalf("actor %d %s %s got %d want %d: %s", actor, method, url, w.Code, status, w.Body.String())
			}
			return w.Body.String()
		}
		sub := rdb.Subscribe(c, authx.UserChannel(ids[0]), authx.UserChannel(ids[1]), authx.UserChannel(ids[2]))
		defer sub.Close()
		for range ids {
			if _, e := sub.Receive(c); e != nil {
				t.Fatal(e)
			}
		}
		events := func(wantOwner bool) {
			t.Helper()
			wait, cancel := context.WithTimeout(c, 3*time.Second)
			defer cancel()
			channel, marker := authx.UserChannel(ids[0]), "hub-fixture-"+uuid.NewString()
			if n, e := rdb.Publish(wait, channel, marker).Result(); e != nil || n != 1 {
				t.Fatalf("hub marker subscribers=%d: %v", n, e)
			}
			for {
				ev, e := sub.ReceiveMessage(wait)
				if e != nil {
					t.Fatal(e)
				}
				if ev.Channel == channel && ev.Payload == marker {
					break
				}
				if !wantOwner || ev.Channel != channel || ev.Payload != `{"type":"travel.updated","conversationId":0,"travelScope":"trips"}` {
					t.Fatalf("unexpected community invalidation: %v", ev)
				}
				wantOwner = false
			}
			if wantOwner {
				t.Fatal("missing owner trip invalidation")
			}
		}
		visibility := func(actor int, v string, code int) {
			t.Helper()
			req(actor, "PUT", "/api/feed/travel/me/settings", map[string]string{"visibility": v}, code)
		}
		tripData := travelTrip{Title: "Private community trip", Destination: "Hà Giang", StartDate: today, EndDate: end, Shared: true, Current: true, LookingForCompanion: true}
		writeTrip := func(actor int, shared bool, code int) {
			t.Helper()
			tripData.Shared = shared
			req(actor, "PUT", "/api/feed/travel/me/trips/"+trip, tripData, code)
		}
		visibility(0, "details", 200)
		events(true)
		writeTrip(0, true, 200)
		events(true)
		entry := hubInput{Kind: "companion", Title: names[0] + " companion", Body: "Đi bộ cuối tuần", PlaceID: "vn-01", TopicKey: "trekking", Start: today, End: end, Capacity: 1, Published: true, TripID: trip}
		cid := parseID(t, req(0, "PUT", list+"/"+client, entry, 200))
		independent := hubInput{Kind: "event", Title: names[0] + " event", Body: "Đi bộ cùng nhóm", PlaceID: "vn-01", TopicKey: "sự kiện", Start: today, End: end, Capacity: 1, Published: true}
		otherID := parseID(t, req(0, "PUT", list+"/"+independentClient, independent, 200))
		req(2, "PUT", path(otherID)+"/join", nil, 204)
		events(false)
		sqlSnapshot := func(q string, args ...any) string {
			t.Helper()
			var value string
			if e := db.QueryRow(c, q, args...).Scan(&value); e != nil {
				t.Fatal(e)
			}
			return value
		}
		otherRows := func() string {
			return sqlSnapshot(`SELECT jsonb_build_object('entry',(SELECT to_jsonb(e) FROM travel_hub_entries e WHERE id=$1),'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY user_id) FROM travel_hub_members m WHERE entry_id=$1))::text`, otherID)
		}
		independentBefore := otherRows()
		snapshot := func() string {
			return sqlSnapshot(`SELECT jsonb_build_object(
 'entries',(SELECT jsonb_agg(to_jsonb(e) ORDER BY id) FROM travel_hub_entries e WHERE id IN ($1,$2)),
 'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY entry_id,user_id) FROM travel_hub_members m WHERE entry_id IN ($1,$2)),
 'settings',(SELECT to_jsonb(s) FROM travel_passport_settings s WHERE user_id=$3),
 'trip',(SELECT to_jsonb(t) FROM travel_trips t WHERE user_id=$3 AND id=$4::uuid))::text`, cid, otherID, ids[0], trip)
		}
		lookup := list + "?q=" + names[0]
		views := func() []string {
			t.Helper()
			out := []string{req(0, "GET", lookup+"&mine=1", nil, 200), req(3, "GET", lookup+"&mine=1", nil, 200), req(1, "GET", lookup, nil, 200), req(2, "GET", lookup, nil, 200), req(1, "GET", lookup+"&mine=1", nil, 200), req(2, "GET", lookup+"&mine=1", nil, 200), req(0, "GET", path(cid)+"/members", nil, 200), req(3, "GET", path(cid)+"/members", nil, 200)}
			if out[0] != out[1] || out[6] != out[7] {
				t.Fatal("owner devices disagree")
			}
			return out
		}
		fault := func(operation string, attempt func()) {
			t.Helper()
			before, beforeViews := snapshot(), views()
			ident := fmt.Sprintf("hub_roster_commit_fixture_%d", ids[0])
			exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture roster commit fault'; END $$")
			defer exec("DROP FUNCTION " + ident + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER DELETE ON travel_hub_members DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.entry_id=%d) EXECUTE FUNCTION %s()", ident, cid, ident))
			defer exec("DROP TRIGGER " + ident + " ON travel_hub_members")
			attempt()
			if snapshot() != before || !slices.Equal(views(), beforeViews) {
				t.Fatalf("%s failure changed consent, roster or audience views", operation)
			}
			events(false)
		}
		fill := func() {
			t.Helper()
			for _, actor := range []int{1, 2} {
				req(actor, "PUT", path(cid)+"/join", nil, 204)
			}
			req(3, "PUT", fmt.Sprintf("%s/members/%d", path(cid), ids[1]), nil, 204)
			req(0, "PUT", fmt.Sprintf("%s/members/%d", path(cid), ids[2]), nil, 409)
			req(1, "GET", path(cid)+"/members", nil, 403)
			var roster []hubMember
			if e := json.Unmarshal([]byte(req(0, "GET", path(cid)+"/members", nil, 200)), &roster); e != nil || len(roster) != 2 {
				t.Fatal("missing fixture roster", e)
			}
			want := map[int64]bool{ids[1]: true, ids[2]: false}
			for _, member := range roster {
				if accepted, ok := want[member.UserID]; !ok || member.Accepted != accepted {
					t.Fatal("wrong membership state", member)
				}
				delete(want, member.UserID)
			}
			events(false)
		}
		public := func(actor int) bool {
			t.Helper()
			return strings.Contains(req(actor, "GET", lookup, nil, 200), entry.Title)
		}
		revoked := func() {
			t.Helper()
			if public(1) || public(2) || req(3, "GET", path(cid)+"/members", nil, 200) != "[]\n" || otherRows() != independentBefore {
				t.Fatal("listing/roster not revoked exactly or unrelated event changed")
			}
			for _, actor := range []int{1, 2} {
				if strings.Contains(req(actor, "GET", lookup+"&mine=1", nil, 200), entry.Title) {
					t.Fatal("revoked membership still visible to applicant")
				}
				req(actor, "PUT", path(cid)+"/join", nil, 404)
			}
			events(false)
		}
		publish := func(actor int, v bool, code int) {
			t.Helper()
			req(actor, "PATCH", path(cid), map[string]bool{"published": v}, code)
		}
		republish := func() {
			t.Helper()
			publish(3, true, 204)
			if !public(1) || !public(2) || req(0, "GET", path(cid)+"/members", nil, 200) != "[]\n" {
				t.Fatal("explicit republish restored old roster")
			}
			events(false)
		}
		fill()
		fault("unpublish", func() { publish(0, false, 503) })
		publish(3, false, 204)
		revoked()
		events(false)
		republish()
		fill()
		fault("passport visibility", func() { visibility(0, "counts", 503) })
		visibility(3, "counts", 200)
		events(true)
		revoked()
		publish(0, true, 404)
		visibility(3, "details", 200)
		events(true)
		revoked()
		republish()
		fill()
		fault("trip sharing", func() { writeTrip(0, false, 503) })
		writeTrip(3, false, 200)
		events(true)
		revoked()
		publish(0, true, 404)
		writeTrip(3, true, 200)
		events(true)
		revoked()
		republish()
	})
	q := hubInput{Kind: "question", Title: "Question fixture", Body: "Where to hike?", PlaceID: "vn-01", TopicKey: "hỏi đáp"}
	draft := list + "/65089e8a-3990-47b4-a044-6683992ec741"
	question := parseID(t, request(0, "PUT", draft, q, 200))
	if retry := parseID(t, request(0, "PUT", draft, q, 200)); retry != question {
		t.Fatal("duplicate")
	}
	if got := request(1, "GET", list, nil, 200); strings.Contains(got, q.Title) {
		t.Fatal("private question leaked", got)
	}
	request(1, "GET", path(question)+"/answers", nil, 404)
	request(1, "PATCH", path(question), map[string]bool{"published": true}, 404)
	request(0, "PATCH", path(question), map[string]bool{"published": true}, 204)
	if got := request(1, "GET", list+"?kind=question&place=vn-01", nil, 200); !strings.Contains(got, q.Title) {
		t.Fatal("public question missing", got)
	}
	if _, err = db.Exec(ctx, "INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,$2,'mute')", ids[1], q.TopicKey); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(request(1, "GET", list, nil, 200), q.Title) {
		t.Fatal("muted question recommended")
	}
	if _, err = db.Exec(ctx, "DELETE FROM topic_preferences WHERE user_id=$1", ids[1]); err != nil {
		t.Fatal(err)
	}
	replyPath := path(question) + "/answers/65089e8a-3990-47b4-a044-6683992ec742"
	answer := parseID(t, request(1, "PUT", replyPath, map[string]string{"body": "Try a public park"}, 200))
	if parseID(t, request(1, "PUT", replyPath, map[string]string{"body": "Try a public park"}, 200)) != answer {
		t.Fatal("duplicate answer")
	}
	request(1, "PUT", replyPath, map[string]string{"body": "changed"}, 409)
	helpful := fmt.Sprintf("%s/answer/%d/helpful", path(question), answer)
	request(1, "PUT", helpful, nil, 403)
	request(0, "PUT", helpful, nil, 204)
	if got := request(2, "GET", path(question)+"/answers", nil, 200); !strings.Contains(got, `"helpful":true`) {
		t.Fatal("helpful missing", got)
	}
	request(0, "DELETE", helpful, nil, 204)
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[2], ids[1]); err != nil {
		t.Fatal(err)
	}
	if got := request(2, "GET", path(question)+"/answers", nil, 200); strings.Contains(got, "Try a public park") {
		t.Fatal("blocked answer leaked", got)
	}
	request(2, "POST", "/api/feed/reports", map[string]any{"targetType": "travel_reply", "targetId": answer, "reason": "report fixture"}, 404)
	request(0, "POST", "/api/feed/reports", map[string]any{"targetType": "travel_reply", "targetId": answer, "reason": "report fixture"}, 201)
	request(0, "GET", "/api/feed/moderation/reports", nil, 403)
	if _, err = db.Exec(ctx, "INSERT INTO feed_moderators(user_id) VALUES($1)", ids[2]); err != nil {
		t.Fatal(err)
	}
	var reports []moderationReport
	if err = json.Unmarshal([]byte(request(2, "GET", "/api/feed/moderation/reports", nil, 200)), &reports); err != nil {
		t.Fatal(err)
	}
	var reportID int64
	for _, r := range reports {
		if r.TargetType == "travel_reply" && r.TargetID == answer {
			reportID = r.ID
		}
	}
	if reportID == 0 {
		t.Fatal("missing report")
	}
	request(2, "PATCH", fmt.Sprintf("/api/feed/moderation/reports/%d", reportID), map[string]string{"decision": "remove"}, 200)
	if got := request(0, "GET", path(question)+"/answers", nil, 200); strings.Contains(got, "Try a public park") {
		t.Fatal("removed answer visible", got)
	}
	event := hubInput{Kind: "event", Title: "Event fixture", Body: "Meet at a public venue", PlaceID: "vn-01", TopicKey: "sự kiện", Start: today, End: end, Capacity: 1, Published: true}
	eid := parseID(t, request(0, "PUT", list+"/65089e8a-3990-47b4-a044-6683992ec743", event, 200))
	request(1, "PUT", path(eid)+"/join", nil, 204)
	request(1, "PUT", path(eid)+"/join", nil, 204)
	request(2, "PUT", path(eid)+"/join", nil, 409)
	request(2, "GET", path(eid)+"/members", nil, 403)
	if got := request(0, "GET", path(eid)+"/members", nil, 200); !strings.Contains(got, names[1]) {
		t.Fatal("organizer roster missing", got)
	}
	request(1, "DELETE", path(eid)+"/join", nil, 204)
	request(2, "PUT", path(eid)+"/join", nil, 204)
	request(0, "PATCH", path(eid), map[string]bool{"published": false}, 204)
	if got := request(2, "GET", list+"?mine=1", nil, 200); strings.Contains(got, event.Title) {
		t.Fatal("revoked event leaked", got)
	}
	request(0, "PATCH", path(eid), map[string]bool{"published": true}, 204)
	request(2, "PUT", path(eid)+"/join", nil, 204)
	request(0, "DELETE", path(eid), nil, 204)
	if got := request(2, "GET", list+"?mine=1", nil, 200); !strings.Contains(got, `"cancelled":true`) {
		t.Fatal("cancellation missing", got)
	}
	request(1, "PUT", path(eid)+"/join", nil, 409)
	trip := "65089e8a-3990-47b4-a044-6683992ec744"
	if _, err = db.Exec(ctx, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared,current_trip,looking_for_companion) VALUES($1,$2,'Private itinerary title','Hanoi',$3::date,$4::date,true,true,true)`, ids[0], trip, today, end); err != nil {
		t.Fatal(err)
	}
	c := hubInput{Kind: "companion", Title: "Companion fixture", Body: "Looking for a hiking companion", PlaceID: "vn-01", TopicKey: "trekking", Start: today, End: end, Capacity: 1, Published: true, TripID: trip}
	cp := list + "/65089e8a-3990-47b4-a044-6683992ec745"
	request(1, "PUT", cp, c, 400)
	request(0, "PUT", cp, c, 400)
	setVisibility := func(visibility string) {
		t.Helper()
		if _, err := db.Exec(ctx, "INSERT INTO travel_passport_settings(user_id,visibility) VALUES($1,$2) ON CONFLICT(user_id) DO UPDATE SET visibility=EXCLUDED.visibility", ids[0], visibility); err != nil {
			t.Fatal(err)
		}
	}
	setVisibility("details")
	cid := parseID(t, request(0, "PUT", cp, c, 200))
	got := request(1, "GET", list+"?kind=companion&from="+today+"&to="+end, nil, 200)
	if !strings.Contains(got, c.Title) || strings.Contains(got, trip) || strings.Contains(got, "Private itinerary title") {
		t.Fatal("companion projection", got)
	}
	companion := func(actor int) *hubEntry {
		t.Helper()
		var page struct{ Items []hubEntry }
		if err := json.Unmarshal([]byte(request(actor, "GET", list+"?kind=companion", nil, 200)), &page); err != nil {
			t.Fatal(err)
		}
		for i := range page.Items {
			if page.Items[i].ID == cid {
				return &page.Items[i]
			}
		}
		return nil
	}
	if e := companion(1); e == nil || e.Username != names[0] || e.DisplayName != names[0] || e.AvatarURL != "" {
		t.Fatalf("companion owner without a photo: %+v", e)
	}
	if _, err = db.Exec(ctx, "UPDATE users SET display_name='Linh Nguyễn',avatar_ref='avatars/fixture' WHERE id=$1", ids[0]); err != nil {
		t.Fatal(err)
	}
	if e := companion(1); e == nil || e.DisplayName != "Linh Nguyễn" || !strings.HasSuffix(e.AvatarURL, "/api/users/"+names[0]+"/avatar") {
		t.Fatalf("companion owner: %+v", e)
	}
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1]); err != nil {
			t.Fatal(err)
		}
		if got := request(1, "GET", list, nil, 200); strings.Contains(got, names[0]) || strings.Contains(got, "Linh Nguyễn") {
			t.Fatal("blocked owner leaked", got)
		}
		if _, err = db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1]); err != nil {
			t.Fatal(err)
		}
	}
	request(1, "PUT", path(cid)+"/join", nil, 204)
	request(2, "PUT", path(cid)+"/join", nil, 204)
	request(0, "PUT", fmt.Sprintf("%s/members/%d", path(cid), ids[1]), nil, 204)
	request(0, "PUT", fmt.Sprintf("%s/members/%d", path(cid), ids[2]), nil, 409)
	setVisibility("counts")
	request(0, "PATCH", path(cid), map[string]bool{"published": true}, 404)
	setVisibility("details")
	if strings.Contains(request(1, "GET", list+"?kind=companion", nil, 200), c.Title) || request(0, "GET", path(cid)+"/members", nil, 200) != "[]\n" {
		t.Fatal("passport opt-in restored withdrawn listing or roster")
	}
	request(0, "PATCH", path(cid), map[string]bool{"published": true}, 204)
	request(1, "PUT", path(cid)+"/join", nil, 204)
	if _, err = db.Exec(ctx, "UPDATE travel_trips SET shared=false WHERE user_id=$1 AND id=$2", ids[0], trip); err != nil {
		t.Fatal(err)
	}
	if got = request(1, "GET", list+"?kind=companion", nil, 200); strings.Contains(got, c.Title) {
		t.Fatal("revoked trip leaked", got)
	}
	if got = request(0, "GET", path(cid)+"/members", nil, 200); got != "[]\n" {
		t.Fatal("revoked trip registration remained", got)
	}
	if _, err = db.Exec(ctx, `INSERT INTO posts(user_id,content,visibility,place_id) VALUES($1,'public guide','public','vn-01')`, ids[0]); err != nil {
		t.Fatal(err)
	}
	local := hubBase + "/locals?place=vn-01"
	if got = request(1, "GET", local, nil, 200); strings.Contains(got, names[0]) {
		t.Fatal("guide consent missing", got)
	}
	request(0, "PUT", hubBase+"/local-preference", map[string]bool{"enabled": true}, 204)
	if got = request(1, "GET", local, nil, 200); !strings.Contains(got, names[0]) {
		t.Fatal("guide missing", got)
	}
	if _, err = db.Exec(ctx, "UPDATE users SET searchable_by_username=false WHERE id=$1", ids[0]); err != nil {
		t.Fatal(err)
	}
	if got = request(1, "GET", local, nil, 200); strings.Contains(got, names[0]) {
		t.Fatal("search privacy ignored", got)
	}
	if _, err = db.Exec(ctx, "UPDATE users SET searchable_by_username=true WHERE id=$1", ids[0]); err != nil {
		t.Fatal(err)
	}
	request(0, "PUT", hubBase+"/local-preference", map[string]bool{"enabled": false}, 204)
	if got = request(1, "GET", local, nil, 200); strings.Contains(got, names[0]) {
		t.Fatal("guide revocation ignored", got)
	}
}
