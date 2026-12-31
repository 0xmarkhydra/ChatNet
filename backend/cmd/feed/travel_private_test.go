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
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestTravelPrivateValidation(t *testing.T) {
	for _, value := range []string{"Nhật ký\nHà Nội", strings.Repeat("旅", 2000), "🐼"} {
		if !validTravelNote(value) {
			t.Errorf("valid note rejected")
		}
	}
	for _, value := range []string{"", "  ", "a\x00b", strings.Repeat("a", 2001)} {
		if validTravelNote(value) {
			t.Errorf("invalid note accepted")
		}
	}
	for _, code := range []string{"01", "79", "VN", "JP"} {
		if !validTravelWish(code) {
			t.Errorf("valid code rejected: %s", code)
		}
	}
	for _, code := range []string{"00", "jp", "ZZ", "001", "VNM"} {
		if validTravelWish(code) {
			t.Errorf("invalid code accepted: %s", code)
		}
	}
	id := uuid.New()
	now := time.Now().UTC()
	at, parsed, ok := travelNoteCursor(now.Format(time.RFC3339Nano) + "/" + id.String())
	if !ok || parsed != id || !at.Equal(now) {
		t.Fatal("cursor round-trip failed")
	}
	if _, _, ok := travelNoteCursor("invalid"); ok {
		t.Fatal("invalid cursor accepted")
	}
}

func TestTravelReadFilterBoundaries(t *testing.T) {
	maxQuery := strings.Repeat("旅", 120)
	for _, tc := range []struct {
		name, query, year, wantQuery string
		wantYear                     int
		ok                           bool
	}{
		{name: "defaults", ok: true},
		{name: "whitespace only", query: "  ", ok: true},
		{name: "Vietnamese text", query: "  Hội An  ", wantQuery: "Hội An", year: "2026", wantYear: 2026, ok: true},
		{name: "Japanese text", query: "京都", wantQuery: "京都", ok: true},
		{name: "Korean text", query: "서울", wantQuery: "서울", ok: true},
		{name: "literal punctuation", query: "A&B + 50%", wantQuery: "A&B + 50%", ok: true},
		{name: "max Unicode runes", query: maxQuery, wantQuery: maxQuery, ok: true},
		{name: "over max Unicode runes", query: maxQuery + "旅"},
		{name: "minimum year", year: "1900", wantYear: 1900, ok: true},
		{name: "maximum year", year: "2100", wantYear: 2100, ok: true},
		{name: "before minimum year", year: "1899"},
		{name: "after maximum year", year: "2101"},
		{name: "fractional year", year: "2026.5"},
		{name: "invalid year text", year: "this year"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			values := url.Values{"q": {tc.query}, "year": {tc.year}}
			q, year, ok := travelReadFilters(httptest.NewRequest(http.MethodGet, "/?"+values.Encode(), nil))
			if q != tc.wantQuery || year != tc.wantYear || ok != tc.ok {
				t.Fatalf("filter result: query=%q year=%d ok=%t", q, year, ok)
			}
		})
	}
}

func TestTravelPrivateUnauthenticated(t *testing.T) {
	s := &server{}
	for _, h := range []http.HandlerFunc{s.listTravelNotes, s.putTravelNote, s.deleteTravelNote, s.listTravelWishes, s.changeTravelWish, s.listTravelCheckins, s.travelAnnual, s.getTravelNote, s.importTravelLocal} {
		w := httptest.NewRecorder()
		h(w, httptest.NewRequest("GET", "/", nil))
		if w.Code != 401 || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("unauthenticated access not rejected")
		}
	}
}

func TestTravelPrivateIntegration(t *testing.T) {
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
	var ids [2]int64
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("travel_private_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		tokens[i], err = authx.Sign("travel-private-test", id, name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/feed/travel/me/memories", s.listTravelMemories)
	mux.HandleFunc("POST /api/feed/travel/me/memories", s.saveTravelMemories)
	mux.HandleFunc("DELETE /api/feed/travel/me/memories/{id}", s.deleteTravelMemory)
	mux.HandleFunc("GET /api/feed/travel/me/notes", s.listTravelNotes)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/journal", s.travelNotes)
	mux.HandleFunc("PUT /api/feed/travel/me/journal/{id}", s.travelNoteWrite)
	mux.HandleFunc("DELETE /api/feed/travel/me/journal/{id}", s.travelNoteWrite)
	mux.HandleFunc("GET /api/feed/travel/me/notes/{id}", s.getTravelNote)
	mux.HandleFunc("PUT /api/feed/travel/me/import/{id}", s.importTravelLocal)
	mux.HandleFunc("PUT /api/feed/travel/me/notes/{id}", s.putTravelNote)
	mux.HandleFunc("DELETE /api/feed/travel/me/notes/{id}", s.deleteTravelNote)
	mux.HandleFunc("GET /api/feed/travel/me/wishes", s.listTravelWishes)
	mux.HandleFunc("PUT /api/feed/travel/me/wishes/{code}", s.changeTravelWish)
	mux.HandleFunc("DELETE /api/feed/travel/me/wishes/{code}", s.changeTravelWish)
	mux.HandleFunc("GET /api/feed/travel/me/checkins", s.listTravelCheckins)
	mux.HandleFunc("GET /api/feed/travel/me/annual", s.travelAnnual)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/trips", s.listTravelTrips)
	handler := authx.Middleware("travel-private-test", mux)
	request := func(actor int, method, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w
	}
	notes := "/api/feed/travel/me/notes"
	wishes := "/api/feed/travel/me/wishes"
	id := uuid.NewString()
	path := notes + "/" + id
	versionOf := func(w *httptest.ResponseRecorder) string {
		t.Helper()
		var n privateTravelNote
		if err := json.Unmarshal(w.Body.Bytes(), &n); err != nil || n.UpdatedAt.IsZero() {
			t.Fatalf("invalid note version: %v", err)
		}
		return "?version=" + url.QueryEscape(n.UpdatedAt.UTC().Format(time.RFC3339Nano))
	}
	request(0, "PUT", path, `{"content":"missing version"}`, 400)
	request(0, "DELETE", path, "", 400)
	first := request(0, "PUT", path+"?version=new", `{"content":"private note"}`, 200)
	oldVersion := versionOf(first)
	request(0, "PUT", path+"?version=new", `{"content":"duplicate create"}`, 409)
	replay := request(0, "PUT", path+oldVersion, `{"content":"private note"}`, 200)
	if first.Body.String() != replay.Body.String() {
		t.Fatal("note replay changed response")
	}
	request(0, "PUT", notes+"/"+uuid.NewString()+"?version=new", `{"content":"newer note"}`, 200)
	updated := request(0, "PUT", path+oldVersion, `{"content":"updated note"}`, 200)
	newVersion := versionOf(updated)
	if newVersion == oldVersion {
		t.Fatal("edited note version did not advance")
	}
	request(0, "PUT", path+oldVersion, `{"content":"stale edit"}`, 409)
	request(0, "DELETE", path+oldVersion, "", 409)
	request(0, "PUT", path, `{"content":" "}`, 400)
	request(0, "PUT", path, `{"content":"valid","userId":1}`, 400)
	request(0, "GET", notes+"?limit=101", "", 400)
	request(0, "GET", notes+"?after=bad", "", 400)
	type page struct {
		Notes      []privateTravelNote
		NextCursor *string
	}
	var p page
	if err := json.Unmarshal(request(0, "GET", notes+"?limit=1", "", 200).Body.Bytes(), &p); err != nil || len(p.Notes) != 1 || p.NextCursor == nil || p.Notes[0].Content != "newer note" {
		t.Fatalf("first page: %+v %v", p, err)
	}
	next := notes + "?limit=1&after=" + url.QueryEscape(*p.NextCursor)
	if err := json.Unmarshal(request(0, "GET", next, "", 200).Body.Bytes(), &p); err != nil || len(p.Notes) != 1 || p.NextCursor != nil || p.Notes[0].Content != "updated note" {
		t.Fatalf("second page: %+v %v", p, err)
	}
	if w := request(1, "GET", notes, "", 200); !strings.Contains(w.Body.String(), `"notes":[]`) {
		t.Fatal("private notes leaked")
	}
	request(1, "DELETE", path+newVersion, "", 204)
	request(1, "PUT", path+"?version=new", `{"content":"separate note"}`, 200)
	if w := request(0, "GET", notes, "", 200); !strings.Contains(w.Body.String(), "updated note") || strings.Contains(w.Body.String(), "separate note") {
		t.Fatal("cross-owner mutation")
	}
	request(0, "DELETE", path+newVersion, "", 204)
	request(0, "DELETE", path+newVersion, "", 204)
	request(0, "PUT", path+newVersion, `{"content":"late edit"}`, 409)
	request(0, "GET", path, "", 404)
	request(0, "PUT", wishes+"/01", "", 204)
	request(0, "PUT", wishes+"/01", "", 204)
	request(0, "PUT", wishes+"/JP", "", 204)
	request(0, "PUT", wishes+"/ZZ", "", 400)
	request(1, "DELETE", wishes+"/01", "", 204)
	if w := request(1, "GET", wishes, "", 200); !strings.Contains(w.Body.String(), `"codes":[]`) {
		t.Fatal("private wishes leaked")
	}
	if w := request(0, "GET", wishes, "", 200); !strings.Contains(w.Body.String(), `"codes":["01","JP"]`) {
		t.Fatal("wishes missing or duplicated")
	}
	request(0, "DELETE", wishes+"/01", "", 204)
	request(0, "DELETE", wishes+"/01", "", 204)
	if w := request(0, "GET", wishes, "", 200); !strings.Contains(w.Body.String(), `"codes":["JP"]`) {
		t.Fatal("wish deletion failed")
	}
	// Search and yearly counts cover the database, not only the first client page.
	var username string
	if err := db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", ids[0]).Scan(&username); err != nil {
		t.Fatal(err)
	}
	// Annual summaries use UTC. A date cast in the server zone can shift Jan 1 into the previous year.
	for _, item := range []struct {
		actor                     int
		content, date, visibility string
	}{
		{0, "📍 Hà Nội [map:21,105]", "2025-01-01", "private"},
		{0, "📍 Hà Nội — kỷ niệm", "2026-05-03", "public"},
		{0, "Regular post Hà Nội", "2026-06-01", "public"},
		{1, "📍 Hà Nội — other account", "2026-05-03", "public"},
	} {
		var postID int64
		if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,created_at,visibility) VALUES($1,$2,$3::date::timestamp AT TIME ZONE 'UTC',$4) RETURNING id`, ids[item.actor], item.content, item.date, item.visibility).Scan(&postID); err != nil {
			t.Fatal(err)
		}
		if item.content == "📍 Hà Nội — kỷ niệm" {
			if _, err := db.Exec(ctx, `INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'test-ref','test.jpg','image/jpeg',1,'image'),($1,'test-video','test.mp4','video/mp4',1,'video')`, postID); err != nil {
				t.Fatal(err)
			}
		}
	}
	if _, err := db.Exec(ctx, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared) VALUES($1,$2,'Chuyến đi','Hà Nội','2026-04-01','2026-04-03',false),($1,$3,'Chuyến khác','Huế','2025-04-01','2025-04-03',true)`, ids[0], uuid.NewString(), uuid.NewString()); err != nil {
		t.Fatal(err)
	}
	checkins := "/api/feed/travel/me/checkins"
	var memories struct {
		Checkins   []travelMemory
		NextCursor *int64
	}
	if err := json.Unmarshal(request(0, "GET", checkins+"?q=ha+noi&limit=1", "", 200).Body.Bytes(), &memories); err != nil || len(memories.Checkins) != 1 || memories.NextCursor == nil || memories.Checkins[0].MediaCount != 2 {
		t.Fatalf("search page: %+v %v", memories, err)
	}
	if err := json.Unmarshal(request(0, "GET", fmt.Sprintf("%s?q=ha+noi&limit=1&before=%d", checkins, *memories.NextCursor), "", 200).Body.Bytes(), &memories); err != nil || len(memories.Checkins) != 1 || memories.NextCursor != nil || memories.Checkins[0].CreatedAt.UTC().Year() != 2025 {
		t.Fatalf("second check-in page: %+v %v", memories, err)
	}
	var boundary struct{ Checkins []travelMemory }
	if err := json.Unmarshal(request(0, "GET", checkins+"?year=2025", "", 200).Body.Bytes(), &boundary); err != nil || len(boundary.Checkins) != 1 || !boundary.Checkins[0].CreatedAt.Equal(time.Date(2025, 1, 1, 0, 0, 0, 0, time.UTC)) {
		t.Fatalf("UTC year boundary: %+v %v", boundary, err)
	}
	request(0, "GET", checkins+"?year=abc", "", 400)
	if w := request(0, "GET", checkins+"?year=2026", "", 200); strings.Contains(w.Body.String(), "other account") || strings.Contains(w.Body.String(), "Regular post") || strings.Contains(w.Body.String(), "2025-01-01") {
		t.Fatal("check-in filter leaked unrelated data")
	}
	var annual struct{ Years []travelAnnualRow }
	if err := json.Unmarshal(request(0, "GET", "/api/feed/travel/me/annual", "", 200).Body.Bytes(), &annual); err != nil || len(annual.Years) != 2 || annual.Years[0] != (travelAnnualRow{Year: 2026, TripsCount: 1, CheckinsCount: 1, MemoriesCount: 2}) || annual.Years[1] != (travelAnnualRow{Year: 2025, TripsCount: 1, CheckinsCount: 1}) {
		t.Fatalf("annual: %+v %v", annual, err)
	}
	trips := "/api/feed/travel/passports/" + username + "/trips"
	if w := request(0, "GET", trips+"?q=ha+noi&year=2026", "", 200); !strings.Contains(w.Body.String(), "Hà Nội") || strings.Contains(w.Body.String(), "Huế") {
		t.Fatal("trip search filter failed")
	}
	request(1, "GET", trips+"?q=ha+noi&year=2026", "", 404)
	// Atomic legacy import uses a stable receipt; replay must never overwrite
	// edited notes or resurrect notes/wishes deleted since the first commit.
	importPath := "/api/feed/travel/me/import/" + uuid.NewString()
	importedID := uuid.NewString()
	importedPath := notes + "/" + importedID
	body := fmt.Sprintf(`{"notes":[{"id":%q,"content":"legacy note"}],"codes":["04","JP"]}`, importedID)
	request(0, "PUT", importPath, body, 204)
	imported := request(0, "GET", importedPath, "", 200)
	request(1, "GET", importedPath, "", 404)
	journal := "/api/feed/travel/passports/" + username + "/journal"
	canonical := "/api/feed/travel/me/journal/" + importedID
	if !strings.Contains(request(0, "GET", journal, "", 200).Body.String(), "legacy note") {
		t.Fatal("private import missing from canonical journal")
	}
	if strings.Contains(request(1, "GET", journal, "", 200).Body.String(), "legacy note") {
		t.Fatal("private import leaked to visitor")
	}
	request(0, "PUT", canonical+versionOf(imported), `{"day":"2026-12-15","note":"edited note","shared":false}`, 204)
	request(0, "PUT", canonical+versionOf(imported), `{"day":"2026-12-15","note":"stale note","shared":true}`, 409)
	request(0, "DELETE", canonical+versionOf(imported), "", 409)
	request(0, "PUT", importedPath+versionOf(imported), `{"content":"stale note"}`, 409)
	edited := request(0, "GET", importedPath, "", 200)
	request(0, "DELETE", wishes+"/04", "", 204)
	request(0, "PUT", importPath, body, 204)
	if w := request(0, "GET", importedPath, "", 200); !strings.Contains(w.Body.String(), "edited note") {
		t.Fatal("import overwrote edited note")
	}
	request(0, "PUT", canonical+versionOf(edited), `{"day":"2026-12-15","note":"edited note","shared":true}`, 204)
	request(0, "GET", importedPath, "", 409)
	request(0, "DELETE", importedPath+versionOf(edited), "", 409)
	if !strings.Contains(request(1, "GET", journal, "", 200).Body.String(), "edited note") {
		t.Fatal("explicitly shared note not visible")
	}
	request(0, "PUT", canonical, `{"day":"2026-12-15","note":"edited note","shared":false}`, 204)
	if strings.Contains(request(1, "GET", journal, "", 200).Body.String(), "edited note") {
		t.Fatal("revoked sharing leaked")
	}
	latest := request(0, "GET", importedPath, "", 200)
	request(0, "DELETE", importedPath+versionOf(latest), "", 204)
	request(0, "PUT", importPath, body, 204)
	request(0, "GET", importedPath, "", 404)
	if w := request(0, "GET", wishes, "", 200); strings.Contains(w.Body.String(), `"04"`) {
		t.Fatal("import resurrected deleted wish")
	}
	request(0, "PUT", importPath, `{"notes":[],"codes":["01"]}`, 409)
	request(0, "PUT", "/api/feed/travel/me/import/"+uuid.NewString(), `{"notes":[],"codes":["ZZ"]}`, 400)
	request(1, "PUT", importPath, body, 204)
	request(1, "GET", importedPath, "", 200)
	request(0, "GET", importedPath, "", 404)
	t.Run("journal photos", func(t *testing.T) {
		previous := s.storage
		defer func() { s.storage = previous }()
		s.storage = nil
		if !strings.Contains(request(0, "GET", journal, "", 200).Body.String(), `"photoLimit":0`) {
			t.Fatal("advertised unconfigured uploads")
		}
		path := "/api/feed/travel/me/journal/" + uuid.NewString()
		body := fmt.Sprintf(`{"day":"2026-12-16","note":"pin [map:21.030000,105.850000]","photos":[{"storageRef":"s3://album/chatnet/feed/%d/a.jpg","name":"a.jpg"}]}`, ids[0])
		request(0, "PUT", path+"?version=new", body, 503)
		configureAlbumTestStore(t, s)
		if !strings.Contains(request(0, "GET", journal, "", 200).Body.String(), `"photoLimit":4`) {
			t.Fatal("journal photo support missing")
		}
		request(1, "PUT", path+"?version=new", body, 400)
		request(0, "PUT", path+"?version=new", strings.ReplaceAll(body, "a.jpg", "b.mp4"), 400)
		request(0, "PUT", path+"?version=new", body, 204)
		if strings.Contains(request(1, "GET", journal, "", 200).Body.String(), "a.jpg") {
			t.Fatal("private photos leaked")
		}
		var out struct{ Notes []travelNote }
		read := func() travelNote {
			if err := json.Unmarshal(request(0, "GET", journal, "", 200).Body.Bytes(), &out); err != nil {
				t.Fatal(err)
			}
			for _, n := range out.Notes {
				if strings.HasSuffix(path, n.ID) {
					return n
				}
			}
			t.Fatal("missing journal entry")
			return travelNote{}
		}
		note := read()
		if len(note.Photos) != 1 || note.Photos[0].URL == "" {
			t.Fatal("missing signed photo")
		}
		request(0, "PUT", path, `{"day":"2026-12-16","note":"legacy edit","shared":false}`, 204)
		if len(read().Photos) != 1 {
			t.Fatal("legacy edit dropped photos")
		}
		request(0, "PUT", path, `{"day":"2026-12-16","note":"legacy edit","shared":true}`, 409)
		version := "?version=" + url.QueryEscape(read().UpdatedAt)
		request(0, "PUT", path+version, strings.Replace(body, "{", `{"shared":true,`, 1), 204)
		if !strings.Contains(request(1, "GET", journal, "", 200).Body.String(), "a.jpg") {
			t.Fatal("missing shared photo")
		}
		request(0, "PUT", path+version, body, 409)
		request(0, "PUT", path+"?version="+url.QueryEscape(read().UpdatedAt), `{"day":"2026-12-16","note":"no photo","photos":[]}`, 204)
		if len(read().Photos) != 0 {
			t.Fatal("photos not removed")
		}
	})
	t.Run("album", func(t *testing.T) { checkTravelAlbum(t, s, ids[1], request) })
}
