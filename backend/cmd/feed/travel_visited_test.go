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
	geo := testBundledTravelGeography(t)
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
	t.Run("long_destination_history_media_boundaries", func(t *testing.T) {
		const label = "Làng Mây"
		rows, err := db.Query(ctx, `INSERT INTO posts(user_id,content,visibility)
 SELECT $1,'📍 Làng Mây'||chr(10)||'Kỷ niệm '||i,'private' FROM generate_series(1,51) i ORDER BY i RETURNING id`, id)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		var history []int64
		for rows.Next() {
			var post int64
			if err := rows.Scan(&post); err != nil {
				t.Fatal(err)
			}
			history = append(history, post)
		}
		if err := rows.Err(); err != nil || len(history) != 51 {
			t.Fatalf("fixture %d: %v", len(history), err)
		}
		rows.Close()
		slices.Sort(history)
		hasMedia := map[int]bool{2: true, 3: true, 26: true, 27: true}
		for i := range hasMedia {
			for pos, kind := range []string{"video", "image", "image"} {
				ext, typ := "mp4", "video/mp4"
				if kind == "image" {
					ext, typ = "jpg", "image/jpeg"
				}
				name := fmt.Sprintf("visit-%d-%d.%s", i, pos, ext)
				exec("INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,$2,$3,$4,123,$5,$6)", history[i], "s3://private-media/chatnet/feed/"+name, name, typ, kind, pos)
			}
		}
		snapshot := func(ignoreVersionOf int64) string {
			t.Helper()
			var result string
			if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'posts',(SELECT jsonb_agg(CASE WHEN p.id=$2 THEN to_jsonb(p)-'version' ELSE to_jsonb(p) END ORDER BY p.id) FROM posts p WHERE p.user_id=$1),
 'attachments',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM post_attachments a JOIN posts p ON p.id=a.post_id WHERE p.user_id=$1))::text`, id, ignoreVersionOf).Scan(&result); err != nil {
				t.Fatal(err)
			}
			return result
		}
		before := snapshot(0)
		group := read(id, "?q=lang+may", 200)
		if len(group.Items) != 1 || group.NextCursor != 0 || group.Items[0].Label != label || group.Items[0].PostID != history[50] || group.Items[0].Visits != 51 ||
			len(group.Items[0].Media) != 1 || group.Items[0].Media[0].Kind != "image" || !strings.Contains(group.Items[0].Media[0].URL, "visit-27-1.jpg") {
			t.Fatal("group representative, visit count or older cover mismatch")
		}
		path := fmt.Sprintf("?at=%d", history[50])
		var beforeID int64
		for consumed := 0; consumed < 51; consumed += 24 {
			query := path
			if beforeID != 0 {
				query += fmt.Sprintf("&before=%d", beforeID)
			}
			p := read(id, query, 200)
			end := min(consumed+24, 51)
			if len(p.Items) != end-consumed {
				t.Fatalf("page %d got %d", consumed, len(p.Items))
			}
			for j, item := range p.Items {
				i := 50 - consumed - j
				if item.PostID != history[i] || item.Label != label || item.Visits != 1 || item.Content != fmt.Sprintf("📍 Làng Mây\nKỷ niệm %d", i+1) {
					t.Fatalf("visit %d order or content mismatch", i)
				}
				if hasMedia[i] {
					if len(item.Media) != 3 {
						t.Fatalf("visit %d missing media", i)
					}
					for pos, kind := range []string{"video", "image", "image"} {
						ext := "jpg"
						if kind == "video" {
							ext = "mp4"
						}
						if item.Media[pos].Kind != kind || !strings.Contains(item.Media[pos].URL, fmt.Sprintf("visit-%d-%d.%s", i, pos, ext)) {
							t.Fatalf("visit %d media order", i)
						}
					}
				} else if len(item.Media) != 0 {
					t.Fatalf("visit %d unexpected media", i)
				}
			}
			beforeID = p.Items[len(p.Items)-1].PostID
			if end < 51 && p.NextCursor != beforeID || end == 51 && p.NextCursor != 0 {
				t.Fatalf("page %d cursor %d", consumed, p.NextCursor)
			}
		}
		if p := read(id, path+fmt.Sprintf("&before=%d", beforeID), 200); len(p.Items) != 0 || p.NextCursor != 0 {
			t.Fatal("unexpected terminal visit page")
		}
		if snapshot(0) != before {
			t.Fatal("journey reads changed posts or attachments")
		}
		// Correct the destination of the latest visit carrying photos in the
		// fixture. Its media must follow it, with the old destination falling
		// back to the next older photo. No stored attachments are rewritten.
		moved := history[27]
		restorable := snapshot(moved)
		var originalVersion int64
		if err := db.QueryRow(ctx, "SELECT version FROM posts WHERE id=$1", moved).Scan(&originalVersion); err != nil {
			t.Fatal(err)
		}
		originalContent := "📍 Làng Mây\nKỷ niệm 28"
		exec("UPDATE posts SET content=$2 WHERE id=$1", moved, "📍 Làng Nắng\nKỷ niệm 28")
		oldGroup := read(id, "?q=lang+may", 200)
		newGroup := read(id, "?q=lang+nang", 200)
		if len(oldGroup.Items) != 1 || oldGroup.Items[0].Visits != 50 || oldGroup.Items[0].PostID != history[50] || len(oldGroup.Items[0].Media) != 1 ||
			!strings.Contains(oldGroup.Items[0].Media[0].URL, "visit-26-1.jpg") {
			t.Fatal("original destination did not update count and cover")
		}
		if len(newGroup.Items) != 1 || newGroup.Items[0].Visits != 1 || newGroup.Items[0].PostID != moved || newGroup.Items[0].Label != "Làng Nắng" || len(newGroup.Items[0].Media) != 1 ||
			!strings.Contains(newGroup.Items[0].Media[0].URL, "visit-27-1.jpg") {
			t.Fatal("corrected destination did not retain its visit and cover")
		}
		movedHistory := read(id, fmt.Sprintf("?at=%d", moved), 200)
		if len(movedHistory.Items) != 1 || movedHistory.NextCursor != 0 || movedHistory.Items[0].PostID != moved || len(movedHistory.Items[0].Media) != 3 {
			t.Fatal("corrected visit history lost original media")
		}
		exec("UPDATE posts SET content=$2 WHERE id=$1", moved, originalContent)
		restored := read(id, "?q=lang+may", 200)
		if snapshot(moved) != restorable || len(restored.Items) != 1 || restored.Items[0].Visits != 51 || len(restored.Items[0].Media) != 1 ||
			!strings.Contains(restored.Items[0].Media[0].URL, "visit-27-1.jpg") || len(read(id, "?q=lang+nang", 200).Items) != 0 {
			t.Fatal("restoring destination did not restore exact data and cover")
		}
		var restoredVersion int64
		if err := db.QueryRow(ctx, "SELECT version FROM posts WHERE id=$1", moved).Scan(&restoredVersion); err != nil || restoredVersion != originalVersion+2 {
			t.Fatal("destination correction and restoration must advance the revision", err)
		}
	})
}
