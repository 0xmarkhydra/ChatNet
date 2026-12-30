package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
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

func TestTravelCommunityScheduleBoundaries(t *testing.T) {
	start := time.Now().UTC().Truncate(24*time.Hour).AddDate(0, 0, 7)
	date := func(days int) string { return start.AddDate(0, 0, days).Format("2006-01-02") }
	base := hubInput{Kind: "event", Title: "  Hội An  ", Body: "  旅の記録  ", PlaceID: "vn-01", TopicKey: "du lịch", Start: date(0), End: date(0), Capacity: 1}
	for _, tc := range []struct {
		name string
		edit func(*hubInput)
		ok   bool
	}{
		{"one day one participant", func(v *hubInput) {}, true},
		{"thirty participants", func(v *hubInput) { v.Capacity = 30 }, true},
		{"zero participants", func(v *hubInput) { v.Capacity = 0 }, false},
		{"over thirty participants", func(v *hubInput) { v.Capacity = 31 }, false},
		{"maximum duration", func(v *hubInput) { v.End = date(366) }, true},
		{"over maximum duration", func(v *hubInput) { v.End = date(367) }, false},
		{"end before start", func(v *hubInput) { v.End = date(-1) }, false},
		{"impossible date", func(v *hubInput) { v.End = "2027-02-30" }, false},
		{"companion with itinerary", func(v *hubInput) { v.Kind = "companion"; v.TripID = "11111111-1111-4111-8111-111111111111" }, true},
		{"companion without itinerary", func(v *hubInput) { v.Kind = "companion" }, true},
		{"unsupported kind", func(v *hubInput) { v.Kind = "other" }, false},
		{"max title runes", func(v *hubInput) { v.Title = strings.Repeat("旅", 120) }, true},
		{"over title runes", func(v *hubInput) { v.Title = strings.Repeat("旅", 121) }, false},
		{"max body runes", func(v *hubInput) { v.Body = strings.Repeat("旅", 2000) }, true},
		{"over body runes", func(v *hubInput) { v.Body = strings.Repeat("旅", 2001) }, false},
		{"max topic runes", func(v *hubInput) { v.TopicKey = strings.Repeat("旅", 100) }, true},
		{"over topic runes", func(v *hubInput) { v.TopicKey = strings.Repeat("旅", 101) }, false},
		{"blank title", func(v *hubInput) { v.Title = "  " }, false},
		{"blank body", func(v *hubInput) { v.Body = "  " }, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			v := base
			tc.edit(&v)
			wantTitle, wantBody := strings.TrimSpace(v.Title), strings.TrimSpace(v.Body)
			wantStart, wantEnd, wantCapacity, wantTrip := v.Start, v.End, v.Capacity, v.TripID
			if got := v.valid(); got != tc.ok {
				t.Fatalf("valid=%t want=%t", got, tc.ok)
			}
			if tc.ok && (v.Title != wantTitle || v.Body != wantBody || v.Start != wantStart || v.End != wantEnd || v.Capacity != wantCapacity || v.TripID != wantTrip) {
				t.Fatal("normalization changed schedule or text")
			}
		})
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
		if (path == hubBase+"/trips" || path == hubBase+"/local-preference" || strings.HasPrefix(path, hubBase+"/locals?")) && rec.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("private travel response must not be cached")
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
		trip, client, independentClient, questionClient := uuid.NewString(), uuid.NewString(), uuid.NewString(), uuid.NewString()
		var keys, sessions []string
		start := time.Now().Unix()
		t.Cleanup(func() {
			clean, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			for _, row := range []struct {
				q    string
				args []any
			}{
				{"DELETE FROM feed_reports WHERE reporter_id=ANY($1::bigint[]) AND target_type IN ('travel_entry','travel_reply')", []any{ids}},
				{"DELETE FROM feed_moderators WHERE user_id=$1", []any{ids[2]}},
				{"DELETE FROM travel_hub_entries WHERE owner_id=$1 AND client_id IN ($2::uuid,$3::uuid,$4::uuid)", []any{ids[0], client, independentClient, questionClient}},
				{"DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", []any{ids[0], trip}},
				{"DELETE FROM travel_passport_settings WHERE user_id=$1", []any{ids[0]}},
				{"DELETE FROM auth_sessions WHERE session_id=ANY($1::uuid[])", []any{sessions}},
			} {
				if _, e := db.Exec(clean, row.q, row.args...); e != nil {
					t.Error(e)
				}
			}
			for _, uid := range ids {
				for _, scope := range []string{"hub-read", "hub-edit", "hub-join", "hub-member", "hub-helpful", "hub-answer-edit", "travel-settings", "travel-trip"} {
					for bucket := start / 60; bucket <= time.Now().Unix()/60; bucket++ {
						keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
					}
				}
				for bucket := start / 3600; bucket <= time.Now().Unix()/3600; bucket++ {
					for _, scope := range []string{"hub-create", "hub-answer", "report"} {
						keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
					}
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
		m.Handle("POST /api/feed/reports", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(local.reportFeed)))
		m.Handle("GET /api/feed/moderation/reports", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(local.listModerationReports)))
		m.Handle("PATCH /api/feed/moderation/reports/{id}", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(local.reviewModerationReport)))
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
		checkFault := func(operation, table, change, predicate string, state func() string, projection func() []string, attempt func()) {
			t.Helper()
			before, beforeViews := state(), projection()
			ident := fmt.Sprintf("hub_roster_commit_fixture_%d", ids[0])
			exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture roster commit fault'; END $$")
			defer exec("DROP FUNCTION " + ident + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, change, table, predicate, ident))
			defer exec("DROP TRIGGER " + ident + " ON " + table)
			attempt()
			if state() != before || !slices.Equal(projection(), beforeViews) {
				t.Fatalf("%s failure changed durable rows or audience views", operation)
			}
			events(false)
		}
		fault := func(operation string, attempt func()) {
			t.Helper()
			checkFault(operation, "travel_hub_members", "DELETE", fmt.Sprintf("OLD.entry_id=%d", cid), snapshot, views, attempt)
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
		// Reuse the same real sessions, not a second database or authentication fixture.
		// Question/answer removal must commit together with moderation reports.
		rosterBefore := snapshot()
		question := hubInput{Kind: "question", Title: names[0] + " question", Body: "Đi bộ ở đâu?", PlaceID: "vn-01", TopicKey: "hỏi đáp", Published: true}
		qid := parseID(t, req(0, "PUT", list+"/"+questionClient, question, 200))
		answersPath := path(qid) + "/answers"
		answerPathA, answerPathB := answersPath+"/"+uuid.NewString(), answersPath+"/"+uuid.NewString()
		bodyA, bodyB := map[string]string{"body": "Hà Giang: đèo Mã Pí Lèng"}, map[string]string{"body": "Quy Nhơn: biển Kỳ Co"}
		exec("INSERT INTO feed_moderators(user_id) VALUES($1)", ids[2])
		const queue = "/api/feed/moderation/reports"
		state := func() string {
			return snapshot() + sqlSnapshot(`SELECT jsonb_build_object(
 'question',(SELECT to_jsonb(e) FROM travel_hub_entries e WHERE id=$1),
 'answers',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM travel_hub_answers a WHERE entry_id=$1),
 'reports',(SELECT jsonb_agg(to_jsonb(r) ORDER BY id) FROM feed_reports r WHERE reporter_id=ANY($2::bigint[]) AND target_type IN ('travel_entry','travel_reply')))::text`, qid, ids)
		}
		questionViews := func() []string {
			t.Helper()
			out := []string{req(0, "GET", answersPath, nil, 200), req(3, "GET", answersPath, nil, 200), req(1, "GET", answersPath, nil, 200), req(2, "GET", answersPath, nil, 200), req(2, "GET", queue+"?limit=100", nil, 200), req(2, "GET", queue+"?status=removed&limit=100", nil, 200)}
			if out[0] != out[1] {
				t.Fatal("question owner devices disagree")
			}
			return out
		}
		checkFault("answer creation", "travel_hub_answers", "INSERT", fmt.Sprintf("NEW.entry_id=%d AND NEW.user_id=%d", qid, ids[1]), state, questionViews, func() { req(1, "PUT", answerPathA, bodyA, 503) })
		a := parseID(t, req(1, "PUT", answerPathA, bodyA, 200))
		if parseID(t, req(1, "PUT", answerPathA, bodyA, 200)) != a {
			t.Fatal("answer retry allocated another ID")
		}
		req(1, "PUT", answerPathA, bodyB, 409)
		b := parseID(t, req(2, "PUT", answerPathB, bodyB, 200))
		helpful := func(actor int, answer int64, code int) {
			t.Helper()
			req(actor, "PUT", fmt.Sprintf("%s/answer/%d/helpful", path(qid), answer), nil, code)
		}
		helpful(1, a, 403)
		helpful(0, a, 204)
		checkFault("helpful switch", "travel_hub_answers", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.helpful", b), state, questionViews, func() { helpful(0, b, 503) })
		helpful(3, b, 204)
		for _, actor := range []int{0, 3, 1, 2} {
			var result struct{ Items []hubReply }
			if e := json.Unmarshal([]byte(req(actor, "GET", answersPath, nil, 200)), &result); e != nil || len(result.Items) != 2 {
				t.Fatal("answer list after helpful retry", e)
			}
			for _, answer := range result.Items {
				if (answer.ID == a && (answer.Helpful || answer.Body != bodyA["body"])) || (answer.ID == b && (!answer.Helpful || answer.Body != bodyB["body"])) || (answer.ID != a && answer.ID != b) {
					t.Fatal("incorrect helpful projection", answer)
				}
			}
		}
		// A separately authored answer exercises deletion without altering the
		// two existing replies used by the moderation and helpfulness checks.
		priorState, priorViews := state(), questionViews()
		extra := parseID(t, req(1, "PUT", answersPath+"/"+uuid.NewString(), map[string]string{"body": "Trả lời thử nghiệm"}, 200))
		deletePath := fmt.Sprintf("%s/answer/%d", path(qid), extra)
		withExtra, withExtraViews := state(), questionViews()
		req(0, "DELETE", deletePath, nil, 204)
		req(2, "DELETE", deletePath, nil, 204)
		req(1, "DELETE", fmt.Sprintf("%s/answer/%d", path(cid), extra), nil, 204)
		if state() != withExtra || !slices.Equal(questionViews(), withExtraViews) {
			t.Fatal("non-author or incorrect entry deleted an answer")
		}
		events(false)
		checkFault("author answer deletion", "travel_hub_answers", "DELETE", fmt.Sprintf("OLD.id=%d", extra), state, questionViews, func() {
			req(1, "DELETE", deletePath, nil, 503)
		})
		req(1, "DELETE", deletePath, nil, 204)
		req(1, "DELETE", deletePath, nil, 204)
		if state() != priorState || !slices.Equal(questionViews(), priorViews) {
			t.Fatal("author deletion or retry changed unrelated answers or roster")
		}
		events(false)
		report := func(actor int, kind string, target int64) {
			t.Helper()
			req(actor, "POST", "/api/feed/reports", map[string]any{"targetType": kind, "targetId": target, "reason": "Synthetic moderation report"}, 201)
		}
		report(0, "travel_reply", a)
		report(2, "travel_reply", a)
		report(1, "travel_entry", qid)
		report(2, "travel_entry", qid)
		reportIDs := func(kind string, target int64) []int64 {
			t.Helper()
			var out []int64
			if e := db.QueryRow(c, "SELECT array_agg(id ORDER BY id) FROM feed_reports WHERE target_type=$1 AND target_id=$2 AND reporter_id=ANY($3::bigint[])", kind, target, ids).Scan(&out); e != nil || len(out) != 2 {
				t.Fatal("missing independent reports", e)
			}
			return out
		}
		replyReports, questionReports := reportIDs("travel_reply", a), reportIDs("travel_entry", qid)
		review := func(actor int, id int64, code int) {
			t.Helper()
			req(actor, "PATCH", fmt.Sprintf("%s/%d", queue, id), map[string]string{"decision": "remove"}, code)
		}
		req(1, "GET", queue, nil, 403)
		review(1, replyReports[0], 403)
		events(false)
		checkFault("reply moderation", "feed_reports", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.status='removed'", replyReports[1]), state, questionViews, func() { review(2, replyReports[0], 500) })
		review(2, replyReports[0], 200)
		events(false)
		removed := func(kind string, target int64) {
			t.Helper()
			if got := sqlSnapshot("SELECT count(*)::text FROM feed_reports WHERE target_type=$1 AND target_id=$2 AND reporter_id=ANY($3::bigint[]) AND status='removed' AND reviewed_by=$4 AND reviewed_at IS NOT NULL", kind, target, ids, ids[2]); got != "2" {
				t.Fatal("moderation did not resolve both reports", got)
			}
		}
		removed("travel_reply", a)
		for _, actor := range []int{0, 3, 1, 2} {
			var result struct{ Items []hubReply }
			if e := json.Unmarshal([]byte(req(actor, "GET", answersPath, nil, 200)), &result); e != nil || len(result.Items) != 1 || result.Items[0].ID != b || !result.Items[0].Helpful || result.Items[0].Body != bodyB["body"] {
				t.Fatal("removed reply or unrelated answer incorrect", e)
			}
		}
		afterReply := state()
		review(2, replyReports[1], 409)
		if state() != afterReply || snapshot() != rosterBefore {
			t.Fatal("duplicate review or independent community rows changed")
		}
		events(false)
		checkFault("question moderation cascade", "feed_reports", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.status='removed'", questionReports[1]), state, questionViews, func() { review(2, questionReports[0], 500) })
		review(2, questionReports[0], 200)
		removed("travel_entry", qid)
		removed("travel_reply", a)
		if got := sqlSnapshot("SELECT ((SELECT count(*) FROM travel_hub_entries WHERE id=$1)+(SELECT count(*) FROM travel_hub_answers WHERE entry_id=$1))::text", qid); got != "0" {
			t.Fatal("question cascade incomplete", got)
		}
		for _, actor := range []int{0, 3, 1, 2} {
			req(actor, "GET", answersPath, nil, 404)
			if strings.Contains(req(actor, "GET", lookup+"&kind=question", nil, 200), question.Title) {
				t.Fatal("moderated question visible")
			}
		}
		afterQuestion := state()
		review(2, questionReports[1], 409)
		if state() != afterQuestion || snapshot() != rosterBefore {
			t.Fatal("duplicate question review or independent community rows changed")
		}
		events(false)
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
	checkTrips := func(actor int, start, finish string) {
		t.Helper()
		var items []map[string]string
		if err := json.Unmarshal([]byte(request(actor, "GET", hubBase+"/trips", nil, 200)), &items); err != nil || items == nil {
			t.Fatal("invalid trip chooser envelope", err)
		}
		if start == "" {
			if len(items) != 0 {
				t.Fatal("ineligible or foreign trip returned")
			}
			return
		}
		if len(items) != 1 || len(items[0]) != 4 || items[0]["id"] != trip || items[0]["title"] != "Private itinerary title" || items[0]["startDate"] != start || items[0]["endDate"] != finish {
			t.Fatal("incorrect trip chooser projection")
		}
	}
	checkTrips(0, "", "")
	setVisibility("details")
	checkTrips(0, today, end)
	checkTrips(1, "", "")
	checkTrips(2, "", "")
	for _, flag := range []string{"shared", "current_trip", "looking_for_companion"} {
		if _, err := db.Exec(ctx, "UPDATE travel_trips SET "+flag+"=false WHERE user_id=$1 AND id=$2", ids[0], trip); err != nil {
			t.Fatal(err)
		}
		checkTrips(0, "", "")
		if _, err := db.Exec(ctx, "UPDATE travel_trips SET "+flag+"=true WHERE user_id=$1 AND id=$2", ids[0], trip); err != nil {
			t.Fatal(err)
		}
		checkTrips(0, today, end)
	}
	var utcToday, utcYesterday string
	if err := db.QueryRow(ctx, "SELECT ((now() AT TIME ZONE 'UTC')::date)::text, ((now() AT TIME ZONE 'UTC')::date-1)::text").Scan(&utcToday, &utcYesterday); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "UPDATE travel_trips SET start_date=$3::date,end_date=$3::date WHERE user_id=$1 AND id=$2", ids[0], trip, utcYesterday); err != nil {
		t.Fatal(err)
	}
	checkTrips(0, "", "")
	if _, err := db.Exec(ctx, "UPDATE travel_trips SET end_date=$3::date WHERE user_id=$1 AND id=$2", ids[0], trip, utcToday); err != nil {
		t.Fatal(err)
	}
	checkTrips(0, utcYesterday, utcToday)
	if _, err := db.Exec(ctx, "UPDATE travel_trips SET start_date=$3::date,end_date=$4::date WHERE user_id=$1 AND id=$2", ids[0], trip, today, end); err != nil {
		t.Fatal(err)
	}
	checkTrips(0, today, end)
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
	checkTrips(0, "", "")
	request(0, "PATCH", path(cid), map[string]bool{"published": true}, 404)
	setVisibility("details")
	checkTrips(0, today, end)
	if strings.Contains(request(1, "GET", list+"?kind=companion", nil, 200), c.Title) || request(0, "GET", path(cid)+"/members", nil, 200) != "[]\n" {
		t.Fatal("passport opt-in restored withdrawn listing or roster")
	}
	request(0, "PATCH", path(cid), map[string]bool{"published": true}, 204)
	request(1, "PUT", path(cid)+"/join", nil, 204)
	if _, err = db.Exec(ctx, "UPDATE travel_trips SET shared=false WHERE user_id=$1 AND id=$2", ids[0], trip); err != nil {
		t.Fatal(err)
	}
	checkTrips(0, "", "")
	if got = request(1, "GET", list+"?kind=companion", nil, 200); strings.Contains(got, c.Title) {
		t.Fatal("revoked trip leaked", got)
	}
	if got = request(0, "GET", path(cid)+"/members", nil, 200); got != "[]\n" {
		t.Fatal("revoked trip registration remained", got)
	}
	var guidePost int64
	if err = db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,place_id) VALUES($1,'public guide','public','vn-01') RETURNING id`, ids[0]).Scan(&guidePost); err != nil {
		t.Fatal(err)
	}
	// Neither non-public, archived, removed, untagged nor other-place posts
	// may inflate a consenting author's public guide count or example ID.
	if _, err = db.Exec(ctx, `INSERT INTO posts(user_id,content,visibility,place_id,archived_at,moderation_removed_at) VALUES
 ($1,'friends','friends','vn-01',NULL,NULL),
 ($1,'private','private','vn-01',NULL,NULL),
 ($1,'archived','public','vn-01',NOW(),NULL),
 ($1,'removed','public','vn-01',NULL,NOW()),
 ($1,'untagged','public',NULL,NULL,NULL),
 ($1,'elsewhere','public','vn-79',NULL,NULL)`, ids[0]); err != nil {
		t.Fatal(err)
	}
	local := hubBase + "/locals?place=vn-01"
	prefPath := hubBase + "/local-preference"
	checkPref := func(actor int, want bool) {
		t.Helper()
		var v map[string]bool
		if err := json.Unmarshal([]byte(request(actor, "GET", prefPath, nil, 200)), &v); err != nil || len(v) != 1 {
			t.Fatal("incorrect private local preference", err)
		}
		if enabled, ok := v["enabled"]; !ok || enabled != want {
			t.Fatal("incorrect preference value")
		}
	}
	checkLocal := func(want bool) {
		t.Helper()
		var result struct{ Items []hubLocal }
		if err := json.Unmarshal([]byte(request(1, "GET", local, nil, 200)), &result); err != nil {
			t.Fatal(err)
		}
		n := 0
		for _, item := range result.Items {
			if item.UserID != ids[0] {
				continue
			}
			n++
			if item.Username != names[0] || item.Posts != 1 || item.ExamplePost != guidePost {
				t.Fatal("private or unrelated post inflated guide projection")
			}
		}
		if (want && n != 1) || (!want && n != 0) {
			t.Fatal("incorrect guide visibility")
		}
	}
	failPreference := func(enable bool) {
		t.Helper()
		if _, err := db.Exec(ctx, "CREATE FUNCTION fixture_local_pref_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture local preference commit failure'; END $$"); err != nil {
			t.Fatal(err)
		}
		defer func() {
			if _, err := db.Exec(context.Background(), "DROP FUNCTION fixture_local_pref_fault()"); err != nil {
				t.Error(err)
			}
		}()
		if _, err := db.Exec(ctx, fmt.Sprintf("CREATE CONSTRAINT TRIGGER fixture_local_pref_fault AFTER INSERT OR UPDATE ON travel_local_preferences DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION fixture_local_pref_fault()", ids[0])); err != nil {
			t.Fatal(err)
		}
		defer func() {
			if _, err := db.Exec(context.Background(), "DROP TRIGGER fixture_local_pref_fault ON travel_local_preferences"); err != nil {
				t.Error(err)
			}
		}()
		request(0, "PUT", prefPath, map[string]bool{"enabled": enable}, 503)
		checkPref(0, !enable)
		checkPref(1, false)
		checkLocal(!enable)
	}
	checkPref(0, false)
	checkPref(1, false)
	request(0, "PUT", prefPath, map[string]bool{}, 400)
	failPreference(true)
	if got = request(1, "GET", local, nil, 200); strings.Contains(got, names[0]) {
		t.Fatal("guide consent missing", got)
	}
	request(0, "PUT", hubBase+"/local-preference", map[string]bool{"enabled": true}, 204)
	checkPref(0, true)
	checkPref(1, false)
	checkLocal(true)
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1]); err != nil {
			t.Fatal(err)
		}
		checkLocal(false)
		if _, err := db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1]); err != nil {
			t.Fatal(err)
		}
		checkLocal(true)
	}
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
	failPreference(false)
	request(0, "PUT", hubBase+"/local-preference", map[string]bool{"enabled": false}, 204)
	checkPref(0, false)
	checkLocal(false)
	if got = request(1, "GET", local, nil, 200); strings.Contains(got, names[0]) {
		t.Fatal("guide revocation ignored", got)
	}
	t.Run("community date overlap and cursor pages", func(t *testing.T) {
		marker := "Page fixture " + uuid.NewString()
		// 31 events overlap the selected date, two start later. Use one
		// fixture insert instead of creating 33 accounts or per-row requests.
		rows, err := db.Query(ctx, `INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published)
			SELECT $1,gen_random_uuid(),'event',$2||' '||n,'Itinerary fixture','vn-01','sự kiện',
			CASE WHEN n<=31 THEN $3::date ELSE $4::date+1 END,
			CASE WHEN n<=31 THEN $4::date ELSE $4::date+2 END,4,true
			FROM generate_series(1,33) n RETURNING id,start_date::text`, ids[0], marker, today, end)
		if err != nil {
			t.Fatal(err)
		}
		var allIDs, overlapIDs []int64
		defer func() {
			if _, err := db.Exec(context.Background(), "DELETE FROM travel_hub_entries WHERE owner_id=$1 AND id=ANY($2)", ids[0], allIDs); err != nil {
				t.Error(err)
			}
		}()
		for rows.Next() {
			var id int64
			var date string
			if err := rows.Scan(&id, &date); err != nil {
				rows.Close()
				t.Fatal(err)
			}
			allIDs = append(allIDs, id)
			if date == today {
				overlapIDs = append(overlapIDs, id)
			}
		}
		rows.Close()
		if err := rows.Err(); err != nil || len(allIDs) != 33 || len(overlapIDs) != 31 {
			t.Fatal("invalid page fixture", err)
		}
		slices.Sort(allIDs)
		slices.Reverse(allIDs)
		slices.Sort(overlapIDs)
		slices.Reverse(overlapIDs)
		base := list + "?kind=event&place=vn-01&q=" + url.QueryEscape(marker)
		check := func(query string, want []int64, more bool) {
			t.Helper()
			var page struct {
				Items   []hubEntry
				HasMore bool
			}
			if err := json.Unmarshal([]byte(request(0, "GET", query, nil, 200)), &page); err != nil {
				t.Fatal(err)
			}
			if page.Items == nil || len(page.Items) != len(want) || page.HasMore != more {
				t.Fatalf("unexpected page size/more: %d/%t", len(page.Items), page.HasMore)
			}
			for i, e := range page.Items {
				if e.ID != want[i] || e.Kind != "event" || e.PlaceID != "vn-01" || e.Capacity != 4 || !strings.HasPrefix(e.Title, marker) {
					t.Fatal("wrong order or event metadata")
				}
			}
		}
		check(base, allIDs[:30], true)
		check(base+fmt.Sprintf("&before=%d", allIDs[29]), allIDs[30:], false)
		check(base+fmt.Sprintf("&before=%d", allIDs[32]), nil, false)
		for _, day := range []string{today, end} {
			filtered := base + "&from=" + day + "&to=" + day
			check(filtered, overlapIDs[:30], true)
			check(filtered+fmt.Sprintf("&before=%d", overlapIDs[29]), overlapIDs[30:], false)
			check(filtered+fmt.Sprintf("&before=%d", overlapIDs[30]), nil, false)
		}
		request(0, "GET", base+"&from="+end+"&to="+today, nil, 400)
		request(0, "GET", base+"&from=not-a-date", nil, 400)
		// Publishing a new event must not move already paged rows.
		check(base, allIDs[:30], true)
		var newID int64
		if err := db.QueryRow(ctx, `INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published)
			VALUES($1,gen_random_uuid(),'event',$2,'Itinerary fixture','vn-01','sự kiện',$3::date,$4::date,4,true) RETURNING id`,
			ids[0], marker+" new", today, end).Scan(&newID); err != nil {
			t.Fatal(err)
		}
		allIDs = append(allIDs, newID) // Include the new row in fixture cleanup.
		// Continue the original cursor, then refresh to include the new event.
		check(base+fmt.Sprintf("&before=%d", allIDs[29]), allIDs[30:33], false)
		check(base+fmt.Sprintf("&before=%d", allIDs[32]), nil, false)
		check(base, append([]int64{newID}, allIDs[:29]...), true)
		check(base+fmt.Sprintf("&before=%d", allIDs[28]), allIDs[29:33], false)
	})
	t.Run("answer pagination preserves reply identity", func(t *testing.T) {
		questionID := parseID(t, request(0, "PUT", list+"/"+uuid.NewString(), hubInput{Kind: "question", Title: "Answer page fixture", Body: "What should I pack?", PlaceID: "vn-01", TopicKey: "hỏi đáp", Published: true}, 200))
		defer func() {
			if _, err := db.Exec(context.Background(), "DELETE FROM travel_hub_entries WHERE owner_id=$1 AND id=$2", ids[0], questionID); err != nil {
				t.Error(err)
			}
		}()
		// Seed 32 answers in one statement; both ordinary authors and one
		// helpful answer remain distinct across page boundaries.
		rows, err := db.Query(ctx, `INSERT INTO travel_hub_answers(entry_id,user_id,client_id,body,helpful)
			SELECT $1,CASE WHEN n%2=0 THEN $2::bigint ELSE $3::bigint END,gen_random_uuid(),'Reply '||n,n=1
			FROM generate_series(1,32) n RETURNING id,user_id,body,helpful`, questionID, ids[0], ids[1])
		if err != nil {
			t.Fatal(err)
		}
		var want []hubReply
		for rows.Next() {
			var v hubReply
			if err := rows.Scan(&v.ID, &v.UserID, &v.Body, &v.Helpful); err != nil {
				rows.Close()
				t.Fatal(err)
			}
			if v.UserID == ids[0] {
				v.Username = names[0]
			} else {
				v.Username = names[1]
			}
			want = append(want, v)
		}
		rows.Close()
		if err := rows.Err(); err != nil || len(want) != 32 {
			t.Fatal("invalid reply fixture", err)
		}
		slices.SortFunc(want, func(a, b hubReply) int {
			if a.ID > b.ID {
				return -1
			}
			if a.ID < b.ID {
				return 1
			}
			return 0
		})
		base := path(questionID) + "/answers"
		for _, actor := range []int{0, 1} {
			check := func(query string, expected []hubReply, more bool) {
				t.Helper()
				var page struct {
					Items   []hubReply
					HasMore bool
				}
				if err := json.Unmarshal([]byte(request(actor, "GET", query, nil, 200)), &page); err != nil {
					t.Fatal(err)
				}
				if page.Items == nil || len(page.Items) != len(expected) || page.HasMore != more {
					t.Fatal("answer page size or continuation changed")
				}
				for i, v := range expected {
					v.Mine = v.UserID == ids[actor]
					if page.Items[i] != v {
						t.Fatal("answer identity, text, order or helpful state changed")
					}
				}
			}
			check(base, want[:30], true)
			check(base+fmt.Sprintf("?before=%d", want[29].ID), want[30:], false)
			check(base+fmt.Sprintf("?before=%d", want[31].ID), nil, false)
		}
	})
}
