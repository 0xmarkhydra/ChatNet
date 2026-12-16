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
	for i := range ids {
		username := fmt.Sprintf("place_%d_%d", time.Now().UnixNano(), i)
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
		"GET /api/feed/places/{place}/posts": s.placePosts, "GET /api/posts/{id}": s.detailPost, "PATCH /api/posts/{id}": s.editPost,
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
	geo, err := loadTravelGeography("")
	if err != nil {
		t.Fatal(err)
	}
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
	request(0, "PUT", dest+"/feedback", `{"note":"Please correct the label"}`, 204)
	const queue = "/api/feed/moderation/places"
	request(0, "GET", queue, "", 403)
	if _, err := db.Exec(ctx, "INSERT INTO feed_moderators(user_id) VALUES($1)", ids[2]); err != nil {
		t.Fatal(err)
	}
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
	request(0, "PUT", dest+"/feedback", `{"note":"Changed suggestion"}`, 204)
	request(2, "PUT", review, `{"revision":1,"decision":"dismiss"}`, 409)
	alias := fmt.Sprintf("fixture%d", time.Now().UnixNano())
	defer db.Exec(context.Background(), "UPDATE places SET aliases=replace(aliases,$1,'') WHERE id='wd-Q25281'", " "+alias)
	request(2, "PUT", review, fmt.Sprintf(`{"revision":2,"decision":"alias","alias":%q}`, alias), 204)
	if !strings.Contains(string(request(1, "GET", base+"?q="+alias, "", 200)), "wd-Q25281") {
		t.Fatal("missing approved alias")
	}
	request(2, "PUT", review, `{"revision":2,"decision":"dismiss"}`, 409)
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
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(request(1, "GET", dest+"/posts", "", 200)), "place review") {
		t.Fatal("block")
	}
	if _, err = db.Exec(ctx, "UPDATE posts SET topic_keys='{}',topic_names='{}' WHERE id=$1", p.ID); err != nil {
		t.Fatal(err)
	}
	request(0, "PATCH", path, `{"content":"private","visibility":"private"}`, 200)
	var cleared bool
	if err = db.QueryRow(ctx, "SELECT place_id IS NULL FROM posts WHERE id=$1", p.ID).Scan(&cleared); err != nil || !cleared {
		t.Fatal("private retained place")
	}
}
