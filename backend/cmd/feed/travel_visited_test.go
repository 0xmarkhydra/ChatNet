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
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestJourneyVisited(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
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
	geo, err := loadTravelGeography("")
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("S3_ENDPOINT", "https://s3.example.test")
	t.Setenv("S3_BUCKET", "private-media")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "test-access")
	t.Setenv("S3_SECRET_ACCESS_KEY", "test-secret")
	s := &server{db: db, travelGeo: geo, storage: objectstore.NewFromEnv()}
	const secret = "journey-test-secret"
	handler := authx.Middleware(secret, http.HandlerFunc(s.travelVisited))
	name := fmt.Sprintf("visit_%d", time.Now().UnixNano())
	var id int64
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	add := func(text, place string) int64 {
		t.Helper()
		var post int64
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,place_id) VALUES($1,$2,'private',NULLIF($3,'')) RETURNING id", id, text, place).Scan(&post); err != nil {
			t.Fatal(err)
		}
		return post
	}
	type page struct {
		Items      []visitedPlace
		NextCursor int64
	}
	read := func(actor int64, q string, status int) page {
		t.Helper()
		req := httptest.NewRequest("GET", "/api/feed/travel/me/visited"+q, nil)
		if actor != 0 {
			token, err := authx.Sign(secret, actor, name, name)
			if err != nil {
				t.Fatal(err)
			}
			req.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("status %d %s", w.Code, w.Body.String())
		}
		var out page
		if status == 200 {
			if w.Header().Get("Cache-Control") != "no-store" || strings.Contains(w.Body.String(), "publishLocation") {
				t.Fatal("private response")
			}
			if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil {
				t.Fatal(err)
			}
		}
		return out
	}
	read(0, "", 401)
	read(id, "?at=-1", 400)
	read(id, "?before=1&before=2", 400)
	plain := add("untagged caption", "")
	exec("UPDATE posts SET publish_location=jsonb_build_object('latitude',21.0,'longitude',105.0) WHERE id=$1", plain)
	early := add("📍 Cafe  Mây\nFirst", "")
	exec(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,'s3://private-media/chatnet/feed/cover.jpg','cover.jpg','image/jpeg',15,'image'),($1,'s3://private-media/chatnet/feed/trip.mp4','trip.mp4','video/mp4',20,'video')`, early)
	recent := add("📍 cafe Mây\nSecond", "")
	if got := read(id, "", 200).Items; len(got) != 1 || got[0].Visits != 2 || got[0].PostID != recent || got[0].Country != "" || len(got[0].Media) != 1 || !strings.Contains(got[0].Media[0].URL, "cover.jpg") {
		t.Fatalf("group %+v", got)
	}
	at := fmt.Sprintf("?at=%d", recent)
	if got := read(id, at, 200).Items; len(got) != 2 || got[1].PostID != early || len(got[1].Media) != 2 {
		t.Fatalf("history %+v", got)
	}
	if len(read(id+10000000, at, 200).Items) != 0 {
		t.Fatal("owner isolation")
	}
	add("📍 cafe Mây [map:21.0285,105.8542]", "")
	add("📍 cafe Mây [map:35.6762,139.6503]", "")
	linked := add("Trip", "")
	exec("UPDATE posts SET visibility='public', place_id='wd-Q25281' WHERE id=$1", linked)
	places := read(id, "", 200).Items
	if len(places) != 4 || places[0].Province != "68" || places[0].Label != "Đà Lạt" || places[1].Country != "JP" || places[2].Province != "01" || places[2].Label != "cafe Mây" {
		t.Fatalf("regions %+v", places)
	}
	exec("UPDATE posts SET content='changed' WHERE id=$1", recent)
	exec("DELETE FROM posts WHERE id=$1", early)
	if len(read(id, at, 200).Items) != 0 || len(read(id, "", 200).Items) != 3 {
		t.Fatal("stale history")
	}
	exec("INSERT INTO posts(user_id,content,visibility) SELECT $1,'📍 Stop '||i,'private' FROM generate_series(1,24) i", id)
	read(id, "?q="+strings.Repeat("a", 121), 400)
	if result := read(id, "?q=da+lat", 200); len(result.Items) != 1 || result.Items[0].PostID != linked || result.NextCursor != 0 {
		t.Fatal("accent-insensitive search must include older places")
	}
	first := read(id, "", 200)
	if len(first.Items) != 24 || first.NextCursor != first.Items[23].PostID {
		t.Fatal("invalid page")
	}
	second := read(id, fmt.Sprintf("?before=%d", first.NextCursor), 200)
	if len(second.Items) != 3 || second.NextCursor != 0 {
		t.Fatal("invalid second page")
	}
}
