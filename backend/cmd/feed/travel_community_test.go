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
	parseID := func(raw string) int64 {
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
	q := hubInput{Kind: "question", Title: "Question fixture", Body: "Where to hike?", PlaceID: "vn-01", TopicKey: "hỏi đáp"}
	draft := list + "/65089e8a-3990-47b4-a044-6683992ec741"
	question := parseID(request(0, "PUT", draft, q, 200))
	if retry := parseID(request(0, "PUT", draft, q, 200)); retry != question {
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
	answer := parseID(request(1, "PUT", replyPath, map[string]string{"body": "Try a public park"}, 200))
	if parseID(request(1, "PUT", replyPath, map[string]string{"body": "Try a public park"}, 200)) != answer {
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
	eid := parseID(request(0, "PUT", list+"/65089e8a-3990-47b4-a044-6683992ec743", event, 200))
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
	cid := parseID(request(0, "PUT", cp, c, 200))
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
