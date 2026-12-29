package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestPlaceDiscoveryIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to run PostgreSQL place discovery test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	secret := "place-integration-secret"

	ids := make([]int64, 3)
	tokens := make([]string, 3)
	names := make([]string, 3)
	for i := range ids {
		username := fmt.Sprintf("place_%d_%d", time.Now().UnixNano(), i)
		names[i] = username
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", username+"@example.invalid", username).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], username, username)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	for route, handler := range map[string]http.HandlerFunc{
		"GET /api/feed/moderation/places": s.reviewPlaces, "PUT /api/feed/moderation/places/{id}": s.reviewPlaces,
		"GET /api/feed/places": s.places, "PUT /api/feed/places/{place}/save": s.placeWrite,
		"DELETE /api/feed/places/{place}/save": s.placeWrite, "PUT /api/feed/places/{place}/feedback": s.placeWrite,
		"GET /api/feed/discover/posts": s.discoverPosts, "GET /api/feed/travel/companions": s.travelCompanions,
		"GET /api/feed/places/{place}/media":                   s.placeMedia,
		"GET /api/feed/travel/passports/{username}/trips":      s.listTravelTrips,
		"PUT /api/feed/travel/me/trips/{id}":                   s.putTravelTrip,
		"PUT /api/feed/travel/me/trips/{id}/places/{place}":    s.changeTripPlace,
		"DELETE /api/feed/travel/me/trips/{id}/places/{place}": s.changeTripPlace,
		"GET /api/feed/places/{place}/posts":                   s.placePosts, "GET /api/posts/{id}": s.detailPost, "PATCH /api/posts/{id}": s.editPost,
	} {
		mux.Handle(route, authx.Middleware(secret, handler))
	}
	mux.Handle("GET /api/posts", authx.Middleware(secret, http.HandlerFunc(s.list)))
	mux.Handle("POST /api/posts", authx.Middleware(secret, http.HandlerFunc(s.create)))
	request := func(actor int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, res.Code, want, res.Body.String())
		}
		return res.Body.Bytes()
	}

	const base = "/api/feed/places"
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var list []placeSummary
	if err := json.Unmarshal(request(0, "GET", base, "", 200), &list); err != nil || len(list) < 44 {
		t.Fatalf("catalogue %d %v", len(list), err)
	}
	geo := testBundledTravelGeography(t)
	for _, p := range list {
		if p.Kind == "province" {
			_, code := geo.resolve(p.Latitude, p.Longitude)
			if code != p.ProvinceCode {
				t.Fatal(p)
			}
		}
	}
	var page []placeSummary
	if err := json.Unmarshal(request(0, "GET", base+"?limit=2&offset=1", "", 200), &page); err != nil || len(page) != 2 || page[0].ID != list[1].ID || page[1].ID != list[2].ID {
		t.Fatal("unstable place pagination", err)
	}
	for _, offset := range []string{"-1", "8001", "invalid"} {
		request(0, "GET", base+"?offset="+offset, "", 400)
	}
	for query, want := range map[string]string{"Da Lat": "wd-Q25281", "Hanoi": "vn-01", "Sai Gon": "vn-79", "河内": "vn-01", "Da Nang": "vn-48"} {
		if err := json.Unmarshal(request(0, "GET", base+"?q="+url.QueryEscape(query)+"&limit=1", "", 200), &list); err != nil || len(list) != 1 || list[0].ID != want {
			t.Fatalf("%s: %+v %v", query, list, err)
		}
	}
	request(0, "GET", base+"?limit=81", "", 400)
	request(0, "GET", base+"?province=00", "", 400)
	const dest = "/api/feed/places/wd-Q25281"
	for i := 0; i < 2; i++ {
		request(0, "PUT", dest+"/save", "", 204)
	}
	if !strings.Contains(string(request(0, "GET", base+"?saved=1", "", 200)), "wd-Q25281") || strings.TrimSpace(string(request(1, "GET", base+"?saved=1", "", 200))) != "[]" {
		t.Fatal("saved isolation")
	}
	request(0, "DELETE", dest+"/save", "", 204)
	request(0, "PUT", base+"/unknown/save", "", 404)
	request(0, "PUT", dest+"/feedback", `{"note":"x"}`, 400)
	const queue = "/api/feed/moderation/places"
	request(0, "GET", queue, "", 403)
	if _, err := db.Exec(ctx, "INSERT INTO feed_moderators(user_id) VALUES($1)", ids[2]); err != nil {
		t.Fatal(err)
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'place',(SELECT to_jsonb(p) FROM places p WHERE id='wd-Q25281'),
 'feedback',(SELECT COALESCE(jsonb_agg(to_jsonb(f) ORDER BY id),'[]') FROM place_feedback f WHERE place_id='wd-Q25281'))::text`).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	rollback := func(table, change, predicate string, attempt func()) {
		t.Helper()
		before, priorQueue := snapshot(), string(request(2, "GET", queue, "", 200))
		exec := func(sql string) {
			t.Helper()
			if _, err := db.Exec(ctx, sql); err != nil {
				t.Fatal(err)
			}
		}
		name := fmt.Sprintf("place_feedback_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture feedback commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		attempt()
		if snapshot() != before || string(request(2, "GET", queue, "", 200)) != priorQueue {
			t.Fatal("failed feedback operation changed durable rows or review queue")
		}
	}
	feedbackPredicate := fmt.Sprintf("NEW.user_id=%d AND NEW.place_id='wd-Q25281'", ids[0])
	request(1, "PUT", dest+"/feedback", `{"note":"Independent suggestion"}`, 204)
	independent := func() string {
		t.Helper()
		var row string
		if err := db.QueryRow(ctx, `SELECT to_jsonb(f)::text FROM place_feedback f WHERE user_id=$1 AND place_id='wd-Q25281'`, ids[1]).Scan(&row); err != nil {
			t.Fatal(err)
		}
		return row
	}
	otherFeedback := independent()
	rollback("place_feedback", "INSERT", feedbackPredicate, func() {
		request(0, "PUT", dest+"/feedback", `{"note":"Please correct the label"}`, 500)
	})
	request(0, "PUT", dest+"/feedback", `{"note":"Please correct the label"}`, 204)
	var pending []struct {
		ID       int64
		Revision int64
		Note     string
	}
	if err := json.Unmarshal(request(2, "GET", queue, "", 200), &pending); err != nil || len(pending) == 0 {
		t.Fatal("missing feedback", err)
	}
	var feedbackID int64
	if err := db.QueryRow(ctx, "SELECT id FROM place_feedback WHERE user_id=$1 AND place_id='wd-Q25281'", ids[0]).Scan(&feedbackID); err != nil {
		t.Fatal(err)
	}
	found := false
	for _, item := range pending {
		if item.ID == feedbackID && item.Revision == 1 && item.Note == "Please correct the label" {
			found = true
		}
	}
	if !found {
		t.Fatal("test feedback missing from queue")
	}
	review := fmt.Sprintf("%s/%d", queue, feedbackID)
	request(0, "PUT", review, `{"revision":1,"decision":"verified"}`, 403)
	request(2, "PUT", review, `{"revision":1,"decision":"alias","alias":"  "}`, 400)
	rollback("place_feedback", "UPDATE", feedbackPredicate, func() {
		request(0, "PUT", dest+"/feedback", `{"note":"Changed suggestion"}`, 500)
	})
	request(0, "PUT", dest+"/feedback", `{"note":"Changed suggestion"}`, 204)
	beforeRevisionReplay := snapshot()
	request(0, "PUT", dest+"/feedback", `{"note":"Changed suggestion"}`, 204)
	if snapshot() != beforeRevisionReplay {
		t.Fatal("identical feedback request changed revision or timestamps")
	}
	request(2, "PUT", review, `{"revision":1,"decision":"dismiss"}`, 409)
	alias := fmt.Sprintf("fixture%d", time.Now().UnixNano())
	defer db.Exec(context.Background(), "UPDATE places SET aliases=replace(aliases,$1,'') WHERE id='wd-Q25281'", " "+alias)
	var originalPlace, originalAliases string
	if err := db.QueryRow(ctx, `SELECT (to_jsonb(p)-'aliases')::text,aliases FROM places p WHERE id='wd-Q25281'`).Scan(&originalPlace, &originalAliases); err != nil {
		t.Fatal(err)
	}
	approval := fmt.Sprintf(`{"revision":2,"decision":"alias","alias":%q}`, alias)
	rollback("places", "UPDATE", "NEW.id='wd-Q25281'", func() {
		request(2, "PUT", review, approval, 503)
		for actor := range ids {
			if strings.TrimSpace(string(request(actor, "GET", base+"?q="+alias, "", 200))) != "[]" {
				t.Fatal("uncommitted alias visible in public search")
			}
		}
	})
	request(2, "PUT", review, approval, 204)
	var approvedPlace, approvedAliases string
	if err := db.QueryRow(ctx, `SELECT (to_jsonb(p)-'aliases')::text,aliases FROM places p WHERE id='wd-Q25281'`).Scan(&approvedPlace, &approvedAliases); err != nil || approvedPlace != originalPlace || approvedAliases != strings.TrimSpace(originalAliases+" "+alias) {
		t.Fatal("approval modified non-alias place data or appended aliases incorrectly", err)
	}
	if !strings.Contains(string(request(1, "GET", base+"?q="+alias, "", 200)), "wd-Q25281") {
		t.Fatal("missing approved alias")
	}
	request(2, "PUT", review, `{"revision":2,"decision":"dismiss"}`, 409)
	rollback("place_feedback", "UPDATE", feedbackPredicate, func() {
		request(0, "PUT", dest+"/feedback", `{"note":"A new correction"}`, 500)
	})
	request(0, "PUT", dest+"/feedback", `{"note":"A new correction"}`, 204)
	request(2, "PUT", review, `{"revision":2,"decision":"dismiss"}`, 409)
	beforeDuplicate := snapshot()
	request(2, "PUT", review, fmt.Sprintf(`{"revision":3,"decision":"alias","alias":%q}`, alias), 409)
	if snapshot() != beforeDuplicate || independent() != otherFeedback {
		t.Fatal("duplicate alias review changed existing feedback or place")
	}
	request(2, "PUT", review, `{"revision":3,"decision":"verified"}`, 204)
	if independent() != otherFeedback {
		t.Fatal("review changed independent feedback")
	}
	var verified bool
	if err := db.QueryRow(ctx, `SELECT revision=3 AND decision='verified' AND reviewed_by=$2 AND reviewed_at IS NOT NULL
 FROM place_feedback WHERE id=$1`, feedbackID, ids[2]).Scan(&verified); err != nil || !verified {
		t.Fatal("reopened feedback not reviewed exactly once", err)
	}
	request(2, "PUT", review, `{"revision":3,"decision":"verified"}`, 409)
	body := func(place, visibility string) string {
		b, _ := json.Marshal(map[string]any{"content": "place review", "placeId": place, "visibility": visibility, "publishLocation": map[string]any{"latitude": 21, "longitude": 105, "accuracy": 10, "capturedAt": time.Now().UTC()}})
		return string(b)
	}
	request(0, "POST", "/api/posts", body("bad", "public"), 400)
	request(0, "POST", "/api/posts", body("wd-Q25281", "private"), 400)
	var p post
	if err := json.Unmarshal(request(0, "POST", "/api/posts", body("wd-Q25281", "public"), 201), &p); err != nil || p.Place == nil || p.Place.Name != "Đà Lạt" {
		t.Fatal(err, p)
	}
	path := fmt.Sprintf("/api/posts/%d", p.ID)
	if !strings.Contains(string(request(1, "GET", path, "", 200)), "wd-Q25281") {
		t.Fatal("detail")
	}
	if _, err = db.Exec(ctx, "UPDATE posts SET topic_names=ARRAY['Ẩm thực'],topic_keys=ARRAY['ẩm thực'] WHERE id=$1", p.ID); err != nil {
		t.Fatal(err)
	}
	for _, q := range []string{dest + "/posts?kind=food", base + "/vn-68/posts"} {
		out := string(request(1, "GET", q, "", 200))
		if !strings.Contains(out, "place review") || strings.Contains(out, "latitude") || strings.Contains(out, "publishLocation") {
			t.Fatal(out)
		}
	}
	request(1, "GET", dest+"/posts?kind=other", "", 400)
	for _, q := range []string{"?kind=stay", fmt.Sprintf("?before=%d", p.ID)} {
		if strings.Contains(string(request(1, "GET", dest+"/posts"+q, "", 200)), "place review") {
			t.Fatal(q)
		}
	}
	// Exercise the real authenticated endpoint without contacting object storage.
	t.Setenv("S3_ENDPOINT", "https://storage.example.invalid")
	t.Setenv("S3_BUCKET", "test")
	t.Setenv("S3_REGION", "test")
	t.Setenv("S3_ACCESS_KEY_ID", "test")
	t.Setenv("S3_SECRET_ACCESS_KEY", "test")
	s.storage = objectstore.NewFromEnv()
	run := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	const ranked = base + "?sort=discover&rotation=7"
	request(1, "GET", ranked+"&saved=1", "", 400)
	request(1, "GET", base+"?sort=discover&rotation=-1", "", 400)
	discover := func(viewer int, url string) []discoveryPlace {
		t.Helper()
		var items []discoveryPlace
		out := request(viewer, "GET", url, "", 200)
		if err := json.Unmarshal(out, &items); err != nil || len(items) == 0 || strings.Contains(string(out), "s3://") {
			t.Fatalf("discovery response: %v, %d places", err, len(items))
		}
		return items
	}
	photo := func(viewer int) string {
		t.Helper()
		for _, item := range discover(viewer, ranked) {
			if item.ID == "wd-Q25281" {
				return item.CoverURL
			}
		}
		t.Fatal("destination missing")
		return ""
	}
	ref := fmt.Sprintf("s3://test/chatnet/feed/%d/place.jpg", ids[0])
	run("INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'place.jpg','image/jpeg',1024,'image')", p.ID, ref)
	const trip = "/api/feed/travel/me/trips/374c1a84-5921-4532-a9bd-d51a19a74420"
	const tripBody = `{"title":"Journey","destination":"VN","startDate":"2027-01-10","endDate":"2027-01-11","shared":true}`
	ownTrips := "/api/feed/travel/passports/" + names[1] + "/trips"
	request(1, "PUT", trip+"?place=bad", tripBody, 404)
	if strings.Contains(string(request(1, "GET", ownTrips, "", 200)), "Journey") {
		t.Fatal("failed create did not roll back")
	}
	request(1, "PUT", trip+"?place=wd-Q25281", tripBody, 200)
	stop := trip + "/places/wd-Q25281"
	request(1, "PUT", stop, "", 204)
	request(2, "PUT", stop, "", 404)
	request(2, "DELETE", stop, "", 404)
	if strings.Count(string(request(1, "GET", ownTrips, "", 200)), "wd-Q25281") != 1 {
		t.Fatal("owner stops missing or duplicated")
	}
	run("INSERT INTO travel_passport_settings(user_id,visibility) VALUES($1,'details')", ids[1])
	if out := string(request(2, "GET", ownTrips, "", 200)); !strings.Contains(out, "Journey") || strings.Contains(out, "wd-Q25281") {
		t.Fatal("stops are private")
	}
	const companions = "/api/feed/travel/companions?q=da+lat"
	const global = "/api/feed/discover/posts"
	request(1, "GET", global+"?before=-1", "", 400)
	request(1, "GET", companions+"&limit=0", "", 400)
	run("UPDATE travel_trips SET destination='Đà Lạt',current_trip=true,start_date=(now() AT TIME ZONE 'UTC')::date,end_date=(now() AT TIME ZONE 'UTC')::date WHERE user_id=$1", ids[1])
	sees := func(actor int) bool {
		data := string(request(actor, "GET", companions, "", 200))
		if strings.Contains(data, "wd-Q25281") || strings.Contains(data, "Journey") {
			t.Fatal("companion exposed stops or trip title")
		}
		return strings.Contains(data, names[1])
	}
	if sees(2) {
		t.Fatal("not opted in")
	}
	run("UPDATE travel_trips SET looking_for_companion=true WHERE user_id=$1", ids[1])
	if !sees(2) || sees(1) {
		t.Fatal("companion eligibility")
	}
	run("UPDATE users SET searchable_by_username=false WHERE id=$1", ids[1])
	if sees(2) {
		t.Fatal("companion search ignored account discoverability")
	}
	run("UPDATE users SET searchable_by_username=true WHERE id=$1", ids[1])
	run("UPDATE travel_passport_settings SET visibility='counts' WHERE user_id=$1", ids[1])
	if sees(2) {
		t.Fatal("counts only")
	}
	run("UPDATE travel_passport_settings SET visibility='details' WHERE user_id=$1", ids[1])
	run("UPDATE travel_trips SET shared=false WHERE user_id=$1", ids[1])
	if sees(2) {
		t.Fatal("unshared trip")
	}
	run("UPDATE travel_trips SET shared=true WHERE user_id=$1", ids[1])
	if out := string(request(1, "GET", global+"?q=da+lat", "", 200)); !strings.Contains(out, "place.jpg") || strings.Contains(out, "latitude") || strings.Contains(out, "s3://") {
		t.Fatal("global search or media privacy", out)
	}
	request(1, "DELETE", stop, "", 204)
	if strings.Contains(string(request(1, "GET", ownTrips, "", 200)), "wd-Q25281") {
		t.Fatal("stop still present")
	}
	const gallery = dest + "/media"
	request(1, "GET", gallery+"?before=-1", "", 400)
	if out := string(request(1, "GET", gallery, "", 200)); !strings.Contains(out, "place.jpg") || strings.Contains(out, "s3://") || strings.Contains(out, "latitude") {
		t.Fatal("invalid gallery")
	}
	if strings.Contains(string(request(1, "GET", base+"/vn-68/media", "", 200)), "place.jpg") {
		t.Fatal("inexact tag")
	}
	run(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind)
		SELECT $1,$2::text||i||'.jpg','page.jpg','image/jpeg',1024,'image' FROM generate_series(1,12) i`, p.ID, ref)
	var mediaPage struct {
		Items []placeMediaItem `json:"items"`
		Next  *int64           `json:"nextCursor"`
	}
	if err := json.Unmarshal(request(1, "GET", gallery, "", 200), &mediaPage); err != nil || len(mediaPage.Items) != 12 || mediaPage.Next == nil || *mediaPage.Next != mediaPage.Items[11].ID {
		t.Fatal("incorrect first gallery mediaPage", err)
	}
	cursor := *mediaPage.Next
	if err := json.Unmarshal(request(1, "GET", fmt.Sprintf("%s?before=%d", gallery, cursor), "", 200), &mediaPage); err != nil || len(mediaPage.Items) != 1 || mediaPage.Items[0].ID >= cursor || mediaPage.Next != nil {
		t.Fatal("incorrect gallery continuation", err)
	}
	run("DELETE FROM post_attachments WHERE post_id=$1 AND original_name='page.jpg'", p.ID)
	hit := discover(1, ranked+"&q=da+lat&limit=1")[0]
	if hit.ID != "wd-Q25281" || hit.CoverURL == "" || len(hit.Categories) != 1 || hit.Categories[0] != "food" {
		t.Fatal("search lost place, category or image")
	}
	var discoveryPage struct {
		Items      []discoveryPlace
		NextOffset *int
		Regions    []placeLabel
		Total      int
	}
	checkPage := func(params string) {
		t.Helper()
		if err := json.Unmarshal(request(1, "GET", ranked+"&paged=1"+params, "", 200), &discoveryPage); err != nil {
			t.Fatal(err)
		}
	}
	checkPage("&limit=1")
	if len(discoveryPage.Items) != 1 || discoveryPage.NextOffset == nil || *discoveryPage.NextOffset != 1 || len(discoveryPage.Regions) < 1 || discoveryPage.Total <= 1 {
		t.Fatal("invalid discovery discoveryPage")
	}
	checkPage("&province=68&category=food&limit=1")
	if len(discoveryPage.Items) != 1 || discoveryPage.Items[0].ID != "wd-Q25281" {
		t.Fatal("wrong category or province")
	}
	checkPage("&focus=wd-Q25281&limit=7")
	if len(discoveryPage.Items) < 2 || discoveryPage.Items[0].ID != "wd-Q25281" || discoveryPage.Items[1].ID != "vn-68" || discoveryPage.NextOffset != nil {
		t.Fatal("wrong detail")
	}
	checkPage("&saved=1")
	if discoveryPage.Total != 0 {
		t.Fatal("other user bookmarks")
	}
	first := discover(1, ranked+"&limit=3")
	if len(first) != 3 || first[0].ID != "wd-Q25281" || !strings.HasPrefix(first[0].CoverURL, "https://storage.example.invalid/") {
		t.Fatal("recent public check-in did not rank with signed image")
	}
	if first[1].ID != discover(1, ranked+"&offset=1&limit=1")[0].ID || first[1].CoverURL != "" {
		t.Fatal("unstable pages or unrelated cover")
	}
	run("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'ẩm thực','mute')", ids[1])
	if strings.Contains(string(request(1, "GET", gallery, "", 200)), "place.jpg") {
		t.Fatal("hidden image")
	}
	if strings.Contains(string(request(1, "GET", global, "", 200)), names[0]) {
		t.Fatal("muted globally")
	}
	if photo(1) != "" || photo(2) == "" {
		t.Fatal("topic exclusion is not viewer scoped")
	}
	run("DELETE FROM topic_preferences WHERE user_id=$1", ids[1])
	run("INSERT INTO feed_reports(reporter_id,target_type,target_id,reason) VALUES($1,'post',$2,'wrong place')", ids[1], p.ID)
	if strings.Contains(string(request(2, "GET", gallery, "", 200)), "place.jpg") {
		t.Fatal("unavailable image")
	}
	if strings.Contains(string(request(2, "GET", global, "", 200)), names[0]) {
		t.Fatal("reported globally")
	}
	if photo(2) != "" {
		t.Fatal("pending report still provided a cover")
	}
	run("DELETE FROM feed_reports WHERE reporter_id=$1", ids[1])
	var other post
	if err := json.Unmarshal(request(2, "POST", "/api/posts", body("wd-Q190128", "public"), 201), &other); err != nil {
		t.Fatal(err)
	}
	run("UPDATE posts SET topic_names=ARRAY['Trekking'],topic_keys=ARRAY['trekking'] WHERE id=$1", other.ID)
	run("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'ẩm thực','follow'),($2,'trekking','follow')", ids[1], ids[0])
	if discover(1, ranked)[0].ID != "wd-Q25281" || discover(0, ranked)[0].ID != "wd-Q190128" {
		t.Fatal("viewer preferences ignored")
	}
	run("DELETE FROM topic_preferences WHERE user_id=$1", ids[1])
	run("INSERT INTO saved_places(user_id,place_id) VALUES($1,'wd-Q190128')", ids[1])
	if discover(1, ranked)[0].ID != "wd-Q190128" {
		t.Fatal("saved destination not boosted")
	}
	run("DELETE FROM saved_places WHERE user_id=$1", ids[1])
	run("INSERT INTO post_likes(user_id,post_id) VALUES($1,$2)", ids[1], p.ID)
	if discover(1, ranked)[0].ID != "wd-Q25281" {
		t.Fatal("interaction not reflected")
	}
	// Add another active destination with a lower score than the two leaders.
	// Simple tie breaking alone would always show the same three cards.
	var third post
	if err := json.Unmarshal(request(2, "POST", "/api/posts", body("wd-Q7395483", "public"), 201), &third); err != nil {
		t.Fatal(err)
	}
	var gp struct {
		Items []discoverPost
		Next  *int64 `json:"nextCursor"`
	}
	if err = json.Unmarshal(request(1, "GET", global+"?limit=1", "", 200), &gp); err != nil || len(gp.Items) != 1 || gp.Next == nil || *gp.Next != third.ID {
		t.Fatal("global page", err)
	}
	if err = json.Unmarshal(request(1, "GET", fmt.Sprintf("%s?limit=1&before=%d", global, *gp.Next), "", 200), &gp); err != nil || len(gp.Items) != 1 || gp.Items[0].ID != other.ID {
		t.Fatal("global cursor")
	}
	run("UPDATE posts SET created_at=now()-interval '10 days' WHERE id=$1", third.ID)
	seen := map[string]bool{}
	for i := 0; i < 12; i++ {
		items := discover(1, fmt.Sprintf("%s?sort=discover&rotation=%d&limit=3", base, i))
		if items[0].ID != "wd-Q25281" || items[1].ID != "wd-Q190128" {
			t.Fatal("rotation displaced stronger signals")
		}
		seen[items[2].ID] = true
	}
	if len(seen) < 2 {
		t.Fatal("third destination never rotates")
	}
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	if sees(0) || strings.Contains(string(request(1, "GET", global, "", 200)), names[0]) {
		t.Fatal("block leaked into discovery")
	}
	if strings.Contains(string(request(1, "GET", dest+"/posts", "", 200)), "place review") {
		t.Fatal("block")
	}
	if photo(1) != "" || photo(2) == "" {
		t.Fatal("blocked cover visible or unrelated viewer affected")
	}
	if _, err = db.Exec(ctx, "UPDATE posts SET topic_keys='{}',topic_names='{}' WHERE id=$1", p.ID); err != nil {
		t.Fatal(err)
	}
	request(0, "PATCH", path, `{"content":"private","visibility":"private"}`, 200)
	if photo(2) != "" {
		t.Fatal("private post leaked into discovery")
	}
	var cleared bool
	if err = db.QueryRow(ctx, "SELECT place_id IS NULL FROM posts WHERE id=$1", p.ID).Scan(&cleared); err != nil || !cleared {
		t.Fatal("private retained place")
	}
}
