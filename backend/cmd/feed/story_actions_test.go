package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestStoryActionsIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}

	var users [3]int64
	defer func() {
		for _, id := range users {
			if id != 0 {
				_, _ = db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
			}
		}
	}()
	var names, tokens [3]string
	prefix := fmt.Sprintf("story_action_%d", time.Now().UnixNano())
	for i := range users {
		names[i] = fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("test", users[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}

	s := &server{db: db}
	mux := http.NewServeMux()
	for pattern, handler := range map[string]http.HandlerFunc{
		"GET /api/stories":                   s.listStories,
		"GET /api/stories/references":        s.listStoryReferences,
		"DELETE /api/stories/{id}":           s.deleteStory,
		"GET /api/stories/{id}/like":         s.getStoryLikes,
		"PUT /api/stories/{id}/like":         s.changeStoryLike,
		"DELETE /api/stories/{id}/like":      s.changeStoryLike,
		"GET /api/stories/highlights":        s.listStoryHighlights,
		"PUT /api/stories/{id}/highlight":    s.changeStoryHighlight,
		"DELETE /api/stories/{id}/highlight": s.changeStoryHighlight,
	} {
		mux.Handle(pattern, authx.Middleware("test", handler))
	}
	call := func(actor int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("%s %s: got %d, want %d (%s)", method, path, res.Code, want, res.Body.String())
		}
		return res.Body.Bytes()
	}
	create := func(text string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO stories(user_id, kind, text_content, text_background)
			VALUES($1,'text',$2,'berry') RETURNING id`, users[0], text).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	id, ordinaryID := create("Ghim tin"), create("Tin thường")
	storyPath := fmt.Sprintf("/api/stories/%d", id)
	referencePath := fmt.Sprintf("/api/stories/references?ids=%d,%d", id, ordinaryID)
	var references []story
	if err := json.Unmarshal(call(1, "GET", referencePath, "", 200), &references); err != nil || len(references) != 2 {
		t.Fatalf("active references: %+v, %v", references, err)
	}
	var original story
	for _, item := range references {
		if item.ID == id {
			original = item
		}
	}
	if original.ID != id || original.Text != "Ghim tin" || original.Background != "berry" ||
		original.Author != names[0] || original.AuthorDisplayName != names[0] || original.Attachment != nil {
		t.Fatal("original story projection mismatch")
	}
	likePath, highlightPath := storyPath+"/like", storyPath+"/highlight"
	listPath := "/api/stories/highlights?username=" + names[0]

	call(1, "PUT", likePath, "", 204)
	call(1, "PUT", likePath, "", 204)
	call(0, "PUT", likePath, "", 404)
	if got := string(call(1, "GET", likePath, "", 200)); strings.TrimSpace(got) != `{"liked":true,"emoji":"❤️"}` {
		t.Fatalf("liker state: %s", got)
	}
	if got := string(call(2, "GET", likePath, "", 200)); strings.TrimSpace(got) != `{"liked":false}` {
		t.Fatalf("another viewer saw private information: %s", got)
	}
	var own struct{ Likers []storyLiker }
	if err := json.Unmarshal(call(0, "GET", likePath, "", 200), &own); err != nil || len(own.Likers) != 1 || own.Likers[0].ID != users[1] {
		t.Fatalf("owner likes: %+v, %v", own, err)
	}
	call(1, "PUT", likePath, `{"emoji":"😂"}`, 204)
	call(1, "PUT", likePath, `{"emoji":"🔥"}`, 400)
	call(1, "PUT", likePath, `{"emoji":"😮","extra":1}`, 400)
	if err := json.Unmarshal(call(0, "GET", likePath, "", 200), &own); err != nil || len(own.Likers) != 1 || own.Likers[0].Emoji != "😂" {
		t.Fatalf("changed reaction should replace the heart once: %+v, %v", own, err)
	}
	call(1, "DELETE", likePath, "", 204)
	call(1, "DELETE", likePath, "", 204)
	if got := string(call(1, "GET", likePath, "", 200)); strings.TrimSpace(got) != `{"liked":false}` {
		t.Fatalf("unlike did not persist: %s", got)
	}

	call(1, "PUT", highlightPath, `{"title":"Không được ghim"}`, 404)
	call(0, "PUT", highlightPath, `{"title":" "}`, 400)
	call(0, "PUT", highlightPath, `{"title":"Chuyến đi"}`, 204)
	call(0, "PUT", highlightPath, `{"title":"Chuyến đi mới"}`, 204)
	if _, err := db.Exec(ctx, "UPDATE stories SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1 OR id=$2", id, ordinaryID); err != nil {
		t.Fatal(err)
	}
	if got := strings.TrimSpace(string(call(1, "GET", referencePath, "", 200))); got != "[]" {
		t.Fatalf("expired references, including highlights, must be hidden: %s", got)
	}
	var ordinary []story
	if err := json.Unmarshal(call(1, "GET", "/api/stories?includeText=true", "", 200), &ordinary); err != nil {
		t.Fatal(err)
	}
	for _, item := range ordinary {
		if item.ID == id || item.ID == ordinaryID {
			t.Fatalf("expired story in normal list: %d", item.ID)
		}
	}
	var items []storyHighlight
	if err := json.Unmarshal(call(1, "GET", listPath, "", 200), &items); err != nil || len(items) != 1 || items[0].ID != id || items[0].Title != "Chuyến đi mới" {
		t.Fatalf("highlight should survive expiry with current title: %+v, %v", items, err)
	}
	// Pinning and renaming preserve the original text and creation time.
	if items[0].Text != original.Text || items[0].Background != original.Background ||
		items[0].Author != original.Author || items[0].AuthorDisplayName != original.AuthorDisplayName ||
		!items[0].CreatedAt.Equal(original.CreatedAt) || !items[0].ExpiresAt.Before(original.ExpiresAt) ||
		items[0].Attachment != nil {
		t.Fatal("expired highlight changed original story data")
	}
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[2], users[0]); err != nil {
		t.Fatal(err)
	}
	if got := string(call(2, "GET", listPath, "", 200)); strings.TrimSpace(got) != "[]" {
		t.Fatalf("blocked viewer can see highlight: %s", got)
	}
	active := create("Xoá cả ghim")
	activePath := fmt.Sprintf("/api/stories/%d", active)
	activeReferencePath := fmt.Sprintf("/api/stories/references?ids=%d", active)
	if got := strings.TrimSpace(string(call(2, "GET", activeReferencePath, "", 200))); got != "[]" {
		t.Fatalf("blocked viewer received reference: %s", got)
	}
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[0], users[1]); err != nil {
		t.Fatal(err)
	}
	if got := strings.TrimSpace(string(call(1, "GET", activeReferencePath, "", 200))); got != "[]" {
		t.Fatalf("blocked by author received reference: %s", got)
	}
	if _, err := db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", users[0], users[1]); err != nil {
		t.Fatal(err)
	}
	call(2, "PUT", activePath+"/like", "", 404)
	call(2, "GET", activePath+"/like", "", 404)
	call(0, "PUT", activePath+"/highlight", `{"title":"Sẽ xoá"}`, 204)
	call(0, "DELETE", activePath, "", 204)
	if got := strings.TrimSpace(string(call(1, "GET", activeReferencePath, "", 200))); got != "[]" {
		t.Fatalf("deleted story received reference: %s", got)
	}
	call(1, "DELETE", highlightPath, "", 404)
	call(0, "DELETE", highlightPath, "", 204)
	if got := string(call(1, "GET", listPath, "", 200)); strings.TrimSpace(got) != "[]" {
		t.Fatalf("removed and deleted highlights still visible: %s", got)
	}
	t.Run("older_mixed_story_reference_batch", func(t *testing.T) {
		created := time.Now().UTC().Add(-12 * time.Hour).Truncate(time.Microsecond)
		expires := created.Add(24 * time.Hour)
		want := make([]story, 50)
		track := &storyMusic{Provider: "jamendo", TrackID: "12345", Title: "Fixture journey", Artist: "Fixture artist", Start: 12.5, Duration: 30.25}
		music, err := json.Marshal(track)
		if err != nil {
			t.Fatal(err)
		}
		for i := range want {
			item := &want[i]
			item.Author, item.AuthorDisplayName = names[0], names[0]
			item.CreatedAt, item.ExpiresAt = created, expires
			var err error
			switch i % 3 {
			case 0:
				item.Text, item.Background = fmt.Sprintf("Chuyến đi %d 🌍", i), "berry"
				if i%2 == 0 {
					item.Music = track
					err = db.QueryRow(ctx, `INSERT INTO stories(user_id,kind,text_content,text_background,created_at,expires_at,music)
 VALUES($1,'text',$2,$3,$4,$5,$6::jsonb) RETURNING id`, users[0], item.Text, item.Background, created, expires, music).Scan(&item.ID)
				} else {
					err = db.QueryRow(ctx, `INSERT INTO stories(user_id,kind,text_content,text_background,created_at,expires_at)
 VALUES($1,'text',$2,$3,$4,$5) RETURNING id`, users[0], item.Text, item.Background, created, expires).Scan(&item.ID)
				}
			default:
				kind, typ, ext := "image", "image/png", "png"
				if i%3 == 2 {
					kind, typ, ext = "video", "video/mp4", "mp4"
				}
				item.Attachment = &mediax.Attachment{StorageRef: fmt.Sprintf("fixture/reference-%d.%s", i, ext), Name: fmt.Sprintf("Du lịch %d.%s", i, ext), ContentType: typ, Kind: kind, SizeBytes: int64(100 + i)}
				a := item.Attachment
				err = db.QueryRow(ctx, `INSERT INTO stories(user_id,kind,storage_ref,original_name,content_type,size_bytes,created_at,expires_at)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id`, users[0], a.Kind, a.StorageRef, a.Name, a.ContentType, a.SizeBytes, created, expires).Scan(&item.ID)
			}
			if err != nil {
				t.Fatal(err)
			}
		}
		rows, err := db.Query(ctx, `INSERT INTO stories(user_id,kind,text_content,text_background)
 SELECT $1,'text','New trip '||i,'indigo' FROM generate_series(1,101) i
 RETURNING id,text_content,created_at,expires_at`, users[0])
		if err != nil {
			t.Fatal(err)
		}
		newest := make(map[int64]story, 101)
		for rows.Next() {
			item := story{Author: names[0], AuthorDisplayName: names[0], Background: "indigo"}
			if err := rows.Scan(&item.ID, &item.Text, &item.CreatedAt, &item.ExpiresAt); err != nil {
				rows.Close()
				t.Fatal(err)
			}
			newest[item.ID] = item
		}
		rows.Close()
		if err := rows.Err(); err != nil || len(newest) != 101 {
			t.Fatalf("new story fixture count: %d, %v", len(newest), err)
		}
		var latest []story
		if err := json.Unmarshal(call(1, "GET", "/api/stories?includeText=true", "", 200), &latest); err != nil || len(latest) != 100 {
			t.Fatalf("invalid live list: %d %v", len(latest), err)
		}
		for _, item := range latest {
			expected, ok := newest[item.ID]
			// pgx and JSON may represent the same timestamp with different
			// location pointers; compare the instants, not Go internals.
			item.CreatedAt, item.ExpiresAt = item.CreatedAt.UTC(), item.ExpiresAt.UTC()
			expected.CreatedAt, expected.ExpiresAt = expected.CreatedAt.UTC(), expected.ExpiresAt.UTC()
			if !ok || !reflect.DeepEqual(item, expected) {
				t.Fatalf("live story missing, duplicated or changed: %d", item.ID)
			}
			delete(newest, item.ID)
			for _, old := range want {
				if item.ID == old.ID {
					t.Fatal("older story was not displaced from live list")
				}
			}
		}
		if len(newest) != 1 {
			t.Fatalf("expected one new story outside the live limit, got %d", len(newest))
		}
		snapshot := func() string {
			t.Helper()
			var rows string
			if err := db.QueryRow(ctx, "SELECT jsonb_agg(to_jsonb(s) ORDER BY id)::text FROM stories s WHERE user_id=$1", users[0]).Scan(&rows); err != nil {
				t.Fatal(err)
			}
			return rows
		}
		before := snapshot()
		parts := make([]string, len(want))
		for i := range want {
			parts[len(want)-1-i] = strconv.FormatInt(want[i].ID, 10)
		}
		for _, actor := range []int{0, 1} {
			var got []story
			if err := json.Unmarshal(call(actor, "GET", "/api/stories/references?ids="+strings.Join(parts, ","), "", 200), &got); err != nil || !reflect.DeepEqual(storiesUTC(got), want) {
				t.Fatalf("actor %d older reference batch: %d items, err=%v", actor, len(got), err)
			}
			duplicates := append([]string(nil), parts...)
			duplicates[0] = duplicates[1]
			if err := json.Unmarshal(call(actor, "GET", "/api/stories/references?ids="+strings.Join(duplicates, ","), "", 200), &got); err != nil || !reflect.DeepEqual(storiesUTC(got), want[:49]) {
				t.Fatalf("actor %d duplicate reference batch: %d items, err=%v", actor, len(got), err)
			}
		}
		if snapshot() != before {
			t.Fatal("reference reads changed persisted stories")
		}
	})
}

// Stories decode in the machine zone; the expected values are in UTC.
func storiesUTC(items []story) []story {
	for i := range items {
		items[i].CreatedAt, items[i].ExpiresAt = items[i].CreatedAt.UTC(), items[i].ExpiresAt.UTC()
	}
	return items
}
