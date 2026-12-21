package main

import (
	"chatnet/internal/objectstore"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
)

func TestAlbumRequiresSession(t *testing.T) {
	s := &server{}
	for _, handler := range []http.HandlerFunc{s.listTravelMemories, s.saveTravelMemories, s.deleteTravelMemory} {
		w := httptest.NewRecorder()
		handler(w, httptest.NewRequest("GET", "/", nil))
		if w.Code != 401 || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("private album requires a session")
		}
	}
}

func configureAlbumTestStore(t *testing.T, s *server) {
	storage := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "HEAD" {
			t.Error("expected metadata inspection")
		}
		typ := "image/jpeg"
		if strings.HasSuffix(r.URL.Path, ".mp4") {
			typ = "video/mp4"
		}
		w.Header().Set("Content-Type", typ)
		w.Header().Set("Content-Length", "123")
	}))
	t.Cleanup(storage.Close)
	t.Setenv("S3_ENDPOINT", storage.URL)
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	t.Setenv("S3_BUCKET", "album")
	t.Setenv("S3_REGION", "test")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	s.storage = objectstore.NewFromEnv()
}

func checkTravelAlbum(t *testing.T, s *server, owner int64, req func(int, string, string, string, int) *httptest.ResponseRecorder) {
	configureAlbumTestStore(t, s)
	const path = "/api/feed/travel/me/memories"
	var before int
	if err := s.db.QueryRow(context.Background(), "SELECT count(*) FROM posts WHERE user_id=$1", owner).Scan(&before); err != nil {
		t.Fatal(err)
	}
	body := fmt.Sprintf(`{"place":"Hanoi","attachments":[{"name":"a.jpg","storageRef":"s3://album/chatnet/feed/%d/a.jpg"},{"name":"b.mp4","storageRef":"s3://album/chatnet/feed/%d/b.mp4"}]}`, owner, owner)
	req(0, "POST", path, body, 400)
	req(1, "POST", path, strings.Replace(body, "Hanoi", "  ", 1), 400)
	req(1, "POST", path, strings.Replace(body, "b.mp4", "b.exe", 1), 400)
	req(1, "POST", path, body, 204)
	req(1, "POST", path, body, 204)
	req(1, "POST", path, strings.Replace(body, "Hanoi", "Tokyo", 1), 409)
	req(1, "GET", path+"?after=broken", "", 400)
	var page struct {
		Items      []travelAlbumItem
		NextCursor string
	}
	read := func(after string) travelAlbumItem {
		page.NextCursor = ""
		w := req(1, "GET", path+"?limit=1&after="+url.QueryEscape(after), "", 200)
		if err := json.Unmarshal(w.Body.Bytes(), &page); err != nil || len(page.Items) != 1 || page.Items[0].Media.URL == "" {
			t.Fatalf("invalid page: %v", err)
		}
		return page.Items[0]
	}
	first := read("")
	if page.NextCursor == "" {
		t.Fatal("missing cursor")
	}
	second := read(page.NextCursor)
	if first.ID == second.ID || first.Media.Kind == second.Media.Kind || page.NextCursor != "" {
		t.Fatal("invalid paging or duplicate upload")
	}
	if strings.Contains(req(0, "GET", path, "", 200).Body.String(), "Hanoi") {
		t.Fatal("cross-account leak")
	}
	req(0, "DELETE", path+"/"+first.ID, "", 204)
	if read("").ID != first.ID {
		t.Fatal("cross-account delete")
	}
	if !strings.Contains(req(1, "GET", "/api/feed/travel/me/annual", "", 200).Body.String(), `"memoriesCount":2`) {
		t.Fatal("missing album count")
	}
	var posts int
	if err := s.db.QueryRow(context.Background(), "SELECT count(*) FROM posts WHERE user_id=$1", owner).Scan(&posts); err != nil || posts != before {
		t.Fatalf("unexpected posts %d: %v", posts, err)
	}
	req(1, "DELETE", path+"/"+first.ID, "", 204)
	req(1, "DELETE", path+"/"+first.ID, "", 204)
	if read("").ID != second.ID || page.NextCursor != "" {
		t.Fatal("delete did not persist")
	}
}
