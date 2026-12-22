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

func TestTravelPassportPrivacyIntegration(t *testing.T) {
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
	names := []string{fmt.Sprintf("travel_%d_a", time.Now().UnixNano()), fmt.Sprintf("travel_%d_b", time.Now().UnixNano())}
	ids := make([]int64, 2)
	for i, name := range names {
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	}
	srv := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/feed/travel/passports/{username}", srv.travelSummary)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/trips", srv.listTravelTrips)
	mux.HandleFunc("PUT /api/feed/travel/me/settings", srv.updateTravelVisibility)
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}", srv.putTravelTrip)
	mux.HandleFunc("DELETE /api/feed/travel/me/trips/{id}", srv.deleteTravelTrip)
	handler := authx.Middleware("travel-test", mux)
	request := func(actor int, method, path, body string, status int) *httptest.ResponseRecorder {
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
		return rec
	}
	summaryPath := "/api/feed/travel/passports/" + names[0]
	settings := "/api/feed/travel/me/settings"
	tripPath := "/api/feed/travel/me/trips/65089e8a-3990-47b4-a044-6683992ec722"
	now := time.Now().UTC().Format("2006-01-02")
	trip := fmt.Sprintf(`{"title":"Trip","destination":"Hanoi","startDate":%q,"endDate":%q,"shared":true,"current":true,"lookingForCompanion":true}`, now, now)
	request(0, "PUT", tripPath, trip, 200)
	request(0, "PUT", tripPath, trip, 200)
	load := func(actor int) travelPassport {
		t.Helper()
		rec := request(actor, "GET", summaryPath, "", 200)
		var result travelPassport
		if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil {
			t.Fatal(err)
		}
		if strings.Contains(rec.Body.String(), "latitude") || strings.Contains(rec.Body.String(), "longitude") {
			t.Fatal("raw location exposed")
		}
		return result
	}
	owner := load(0)
	if !owner.IsOwner || owner.TripsCount == nil || *owner.TripsCount != 1 || owner.CurrentTrip == nil || owner.ProvincesVisited != nil || owner.GeographyStatus != "unavailable" {
		t.Fatalf("unexpected owner response: %+v", owner)
	}
	visitor := load(1)
	if visitor.IsOwner || visitor.TripsCount == nil || *visitor.TripsCount != 1 || visitor.ProvincesTotal != nil || visitor.CurrentTrip != nil || visitor.Trips != nil || visitor.Badges != nil {
		t.Fatalf("counts privacy leaked: %+v", visitor)
	}
	request(1, "GET", summaryPath+"/trips", "", 404)
	request(0, "PUT", settings, `{"visibility":"private"}`, 200)
	visitor = load(1)
	if visitor.TripsCount != nil || visitor.CurrentTrip != nil || visitor.ProvincesTotal != nil {
		t.Fatalf("private passport leaked: %+v", visitor)
	}
	request(0, "PUT", settings, `{"visibility":"details"}`, 200)
	visitor = load(1)
	if visitor.CurrentTrip == nil || len(visitor.Trips) != 1 {
		t.Fatalf("details missing: %+v", visitor)
	}
	request(1, "GET", summaryPath+"/trips", "", 200)
	request(0, "PUT", "/api/feed/travel/me/trips/65089e8a-3990-47b4-a044-6683992ec723", trip, 409)
	// Isolated geometry fixtures exercise the real aggregate query; never shipped as boundaries.
	square := func(x1, y1, x2, y2 float64) travelPolygon {
		return travelPolygon{{{x1, y1}, {x2, y1}, {x2, y2}, {x1, y2}, {x1, y1}}}
	}
	srv.travelGeo = &travelGeography{Version: "test-only"}
	for _, f := range []struct {
		country, province string
		polygon           travelPolygon
	}{
		{"VN", "", square(100, 10, 110, 25)}, {"VN", "01", square(104, 20, 106, 22)},
		{"VN", "04", square(106, 20, 108, 22)}, {"JP", "", square(135, 34, 141, 39)},
	} {
		a, err := newTravelArea(f.country, f.province, f.polygon)
		if err != nil {
			t.Fatal(err)
		}
		srv.travelGeo.Areas = append(srv.travelGeo.Areas, a)
	}
	insert := func(user int, visibility string, lat, lon float64, stale bool) int64 {
		t.Helper()
		captured := time.Now().UTC()
		if stale {
			captured = captured.Add(-time.Hour)
		}
		accuracy := 25.0
		raw, err := json.Marshal(postLocation{Latitude: &lat, Longitude: &lon, Accuracy: &accuracy, CapturedAt: captured, PlaceName: "ignored client label"})
		if err != nil {
			t.Fatal(err)
		}
		var id int64
		if err = db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,publish_location) VALUES($1,'travel fixture',$2,$3::jsonb) RETURNING id`, ids[user], visibility, raw).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	one := insert(0, "public", 21, 105, false)
	two := insert(0, "public", 21, 105, false)
	foreign := insert(0, "public", 35, 139, false)
	insert(0, "private", 21, 107, false)
	insert(0, "public", 21, 107, true)
	insert(1, "public", 21, 107, false)
	got := load(0)
	if got.ProvincesVisited == nil || *got.ProvincesVisited != 1 || got.CountriesCount == nil || *got.CountriesCount != 2 || len(got.Provinces) != 1 || got.Provinces[0].Code != "01" || got.GeographyStatus != "ready" {
		t.Fatalf("checkin aggregate: %+v", got)
	}
	request(0, "PUT", settings, `{"visibility":"counts"}`, 200)
	got = load(1)
	if got.ProvincesVisited == nil || *got.ProvincesVisited != 1 || got.Provinces != nil || got.Countries != nil || got.Badges != nil {
		t.Fatalf("location details leaked: %+v", got)
	}
	request(0, "PUT", settings, `{"visibility":"details"}`, 200)
	if _, err = db.Exec(ctx, "DELETE FROM posts WHERE id=$1", one); err != nil {
		t.Fatal(err)
	}
	if got = load(0); *got.ProvincesVisited != 1 {
		t.Fatal("duplicate checkin deletion removed visit")
	}
	if _, err = db.Exec(ctx, "UPDATE posts SET visibility='private' WHERE id=$1", two); err != nil {
		t.Fatal(err)
	}
	if got = load(0); *got.ProvincesVisited != 0 || *got.CountriesCount != 1 {
		t.Fatal("private checkin counted")
	}
	if _, err = db.Exec(ctx, "DELETE FROM posts WHERE id=$1", foreign); err != nil {
		t.Fatal(err)
	}
	if got = load(0); *got.CountriesCount != 0 || len(got.Badges) != 0 {
		t.Fatal("deleted checkin counted")
	}
	// Legacy explicit pin on a published post without a GPS field is eligible.
	var manualID int64
	if err = db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,'public') RETURNING id`, ids[0], "📍 Cao Bang [map:21.000000,107.000000]\ncaption").Scan(&manualID); err != nil {
		t.Fatal(err)
	}
	// A manual destination supersedes the GPS captured while posting abroad.
	devicePost := insert(0, "public", 35, 139, false)
	if _, err = db.Exec(ctx, "UPDATE posts SET content=$1 WHERE id=$2", "📍 Ha Noi [map:21.000000,105.000000]", devicePost); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,'📍 Text only','public'),($1,'📍 Japan [map:35,139]','private')`, ids[0]); err != nil {
		t.Fatal(err)
	}
	if got = load(0); got.ProvincesVisited == nil || *got.ProvincesVisited != 2 || got.CountriesCount == nil || *got.CountriesCount != 1 {
		t.Fatalf("manual pins or GPS precedence incorrect: %+v", got)
	}
	if _, err = db.Exec(ctx, "DELETE FROM posts WHERE id IN ($1,$2)", manualID, devicePost); err != nil {
		t.Fatal(err)
	}
	// Levels use the same evidence: distinct days, photos and accepted companions.
	pho := insert(0, "public", 21, 105, false)
	if _, err = db.Exec(ctx, "UPDATE posts SET content=$1 WHERE id=$2", "📍 Ha Noi [map:21.000000,105.000000]\nĂn phở. "+strings.Repeat("a", 200), pho); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(ctx, "INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'s3://test/pho.jpg','pho.jpg','image/jpeg',1024,'image')", pho); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(ctx, "INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,'65089e8a-3990-47b4-a044-6683992ec722',$2,true)", ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	earned := func(p travelPassport) string {
		codes := []string{}
		for _, badge := range p.BadgeLevels {
			if badge.Level > 0 {
				codes = append(codes, badge.Code)
			}
		}
		return strings.Join(codes, " ")
	}
	if got = load(0); len(got.BadgeLevels) != 30 || earned(got) != "pho story moment friends" {
		t.Fatalf("owner badge levels: %+v", got.BadgeLevels)
	}
	if got = load(1); len(got.BadgeLevels) != 4 || earned(got) != "pho story moment friends" {
		t.Fatalf("visitor badge levels: %+v", got.BadgeLevels)
	}
	for _, hidden := range []string{"counts", "private"} {
		request(0, "PUT", settings, `{"visibility":"`+hidden+`"}`, 200)
		if got = load(1); got.BadgeLevels != nil {
			t.Fatalf("%s passport leaked badge levels", hidden)
		}
	}
	request(0, "PUT", settings, `{"visibility":"details"}`, 200)
	if _, err = db.Exec(ctx, "DELETE FROM posts WHERE id=$1", pho); err != nil {
		t.Fatal(err)
	}
	if got = load(0); earned(got) != "friends" {
		t.Fatalf("deleted check-in kept a badge: %s", earned(got))
	}
	// A visitor cannot delete someone else's trip even with the UUID.
	request(1, "DELETE", tripPath, "", 204)
	if got := load(0); got.TripsCount == nil || *got.TripsCount != 1 {
		t.Fatal("cross-owner mutation")
	}
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0]); err != nil {
		t.Fatal(err)
	}
	request(1, "GET", summaryPath, "", 404)
	request(1, "GET", summaryPath+"/trips", "", 404)
	request(0, "DELETE", tripPath, "", 204)
	request(0, "DELETE", tripPath, "", 204)
	if got := load(0); got.TripsCount == nil || *got.TripsCount != 0 || got.CurrentTrip != nil {
		t.Fatal("deletion did not reconcile summary")
	}
	// Simulate a trip that expired while no one was using the application.
	if _, err = db.Exec(ctx, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared,current_trip,looking_for_companion)
 VALUES($1,'65089e8a-3990-47b4-a044-6683992ec724','Old','Hanoi',((NOW() AT TIME ZONE 'UTC')::date-2),((NOW() AT TIME ZONE 'UTC')::date-1),TRUE,TRUE,TRUE)`, ids[0]); err != nil {
		t.Fatal(err)
	}
	if got := load(0); got.CurrentTrip != nil || len(got.Trips) != 1 || got.Trips[0].Current || got.Trips[0].LookingForCompanion {
		t.Fatalf("expired trip exposed active status: %+v", got)
	}
	rec := request(0, "GET", summaryPath+"/trips", "", 200)
	var listed struct {
		Trips []travelTrip `json:"trips"`
	}
	if err = json.Unmarshal(rec.Body.Bytes(), &listed); err != nil || len(listed.Trips) != 1 || listed.Trips[0].Current || listed.Trips[0].LookingForCompanion {
		t.Fatalf("expired trip list status: %s (%v)", rec.Body.String(), err)
	}
	// Two simultaneous requests after expiry must not create two active trips.
	token, err := authx.Sign("travel-test", ids[0], names[0], names[0])
	if err != nil {
		t.Fatal(err)
	}
	start := make(chan struct{})
	statuses := make(chan int, 2)
	for _, path := range []string{tripPath, "/api/feed/travel/me/trips/65089e8a-3990-47b4-a044-6683992ec723"} {
		go func(path string) {
			<-start
			req := httptest.NewRequest("PUT", path, strings.NewReader(trip))
			req.Header.Set("Authorization", "Bearer "+token)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			statuses <- rec.Code
		}(path)
	}
	close(start)
	a, b := <-statuses, <-statuses
	if !((a == 200 && b == 409) || (a == 409 && b == 200)) {
		t.Fatalf("concurrent trip writes: %d and %d", a, b)
	}
	var currentCount int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_trips WHERE user_id=$1 AND current_trip", ids[0]).Scan(&currentCount); err != nil || currentCount != 1 {
		t.Fatalf("expected one current trip, got %d (%v)", currentCount, err)
	}
	yesterday := time.Now().UTC().AddDate(0, 0, -1).Format("2006-01-02")
	past := fmt.Sprintf(`{"title":"Past","destination":"Hanoi","startDate":%q,"endDate":%q,"shared":true,"current":true,"lookingForCompanion":true}`, yesterday, yesterday)
	rec = request(0, "PUT", "/api/feed/travel/me/trips/65089e8a-3990-47b4-a044-6683992ec725", past, 200)
	var canonical travelTrip
	if err = json.Unmarshal(rec.Body.Bytes(), &canonical); err != nil || canonical.Current || canonical.LookingForCompanion {
		t.Fatalf("past trip write returned active flags: %s (%v)", rec.Body.String(), err)
	}
}
