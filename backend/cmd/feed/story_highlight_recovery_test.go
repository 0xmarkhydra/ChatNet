package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
)

func TestStoryHighlightCommitRecoveryIntegration(t *testing.T) {
	db := newVolumeFixturePool(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	const secret = "story-highlight-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	var users [4]int64
	names := []string{"highlight_owner", "highlight_viewer", "highlight_hidden", "highlight_blocked"}
	for i, name := range names {
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	var tokens [5]string
	for i, user := range []int64{users[0], users[1], users[2], users[3], users[0]} {
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", user, sid)
		var err error
		tokens[i], err = authx.Sign(secret, user, "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"GET /api/stories":                   s.listStories,
		"GET /api/stories/highlights":        s.listStoryHighlights,
		"GET /api/stories/references":        s.listStoryReferences,
		"PUT /api/stories/{id}/highlight":    s.changeStoryHighlight,
		"DELETE /api/stories/{id}/highlight": s.changeStoryHighlight,
	} {
		mux.Handle(route, authx.SessionMiddleware(secret, db, h))
	}
	call := func(actor int, method, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor %d %s %s => %d want %d", actor, method, path, w.Code, want)
		}
		return w
	}
	create := func(user int64, text string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text',$2,'berry') RETURNING id", user, text).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	owner, peer := users[0], users[1]
	id, other := create(owner, "Chuyến đi 🌍"), create(peer, "Peer story")
	path := fmt.Sprintf("/api/stories/%d/highlight", id)
	list := "/api/stories/highlights?username=" + names[0]
	peerList := "/api/stories/highlights?username=" + names[1]
	ref := fmt.Sprintf("/api/stories/references?ids=%d", id)
	exec("INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", owner, users[2])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[3], owner)
	call(1, "PUT", fmt.Sprintf("/api/stories/%d/highlight", other), `{"title":"Peer highlight"}`, 204)
	snapshot := func() string {
		t.Helper()
		var v string
		if err := db.QueryRow(ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY id),'[]')::text FROM stories s").Scan(&v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	read := func(actor int, endpoint string) []storyHighlight {
		t.Helper()
		w := call(actor, "GET", endpoint, "", 200)
		var out []storyHighlight
		if err := json.Unmarshal(w.Body.Bytes(), &out); err != nil || out == nil || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("bad highlight response", err)
		}
		return out
	}
	check := func(title string) {
		t.Helper()
		for _, actor := range []int{0, 1, 2, 3, 4} {
			out := read(actor, list)
			if title == "" || actor == 2 || actor == 3 {
				if len(out) != 0 {
					t.Fatalf("actor %d received hidden highlight", actor)
				}
			} else if len(out) != 1 || out[0].ID != id || out[0].Title != title || out[0].Text != "Chuyến đi 🌍" {
				t.Fatalf("actor %d unexpected highlight", actor)
			}
		}
		if out := read(1, peerList); len(out) != 1 || out[0].ID != other || out[0].Title != "Peer highlight" {
			t.Fatal("peer highlight changed")
		}
	}
	fault := func(method, body, title string) {
		t.Helper()
		before := snapshot()
		exec("CREATE FUNCTION highlight_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture highlight commit fault'; END $$")
		defer exec("DROP FUNCTION highlight_fault()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER highlight_fault AFTER UPDATE ON stories DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d) EXECUTE FUNCTION highlight_fault()", id))
		defer exec("DROP TRIGGER highlight_fault ON stories")
		call(0, method, path, body, 500)
		if snapshot() != before {
			t.Fatal("failed highlight mutation changed committed story")
		}
		check(title)
	}
	check("")
	fault("PUT", `{"title":"Đà Lạt"}`, "")
	call(4, "PUT", path, `{"title":"  Đà Lạt  "}`, 204)
	check("Đà Lạt")
	exec("UPDATE stories SET expires_at=NOW()-interval '1 hour' WHERE id=$1", id)
	if strings.TrimSpace(call(1, "GET", ref, "", 200).Body.String()) != "[]" {
		t.Fatal("expired story remained a live reference")
	}
	fault("PUT", `{"title":"Hà Nội"}`, "Đà Lạt")
	call(4, "PUT", path, `{"title":"Hà Nội"}`, 204)
	check("Hà Nội")
	before := snapshot()
	call(1, "PUT", path, `{"title":"not mine"}`, 404)
	call(1, "DELETE", path, "", 404)
	for _, body := range []string{`{"title":" "}`, `{"title":"x","extra":true}`, `{"title":"x"}{}`, `{"title":"\u0000"}`, fmt.Sprintf(`{"title":%q}`, strings.Repeat("🌍", 41))} {
		call(4, "PUT", path, body, 400)
	}
	if snapshot() != before {
		t.Fatal("denied requests changed story data")
	}
	fault("DELETE", "", "Hà Nội")
	call(4, "DELETE", path, "", 204)
	check("")
	call(0, "PUT", path, `{"title":"Expired"}`, 404)
	call(0, "DELETE", path, "", 404)
	// An expired ordinary story cannot be resurrected; a full collection can edit existing highlights.
	exec("INSERT INTO stories(user_id,kind,text_content,text_background,highlight_title) SELECT $1,'text','fixture','berry','existing-'||i FROM generate_series(1,99) i", owner)
	first, second := create(owner, "first"), create(owner, "second")
	type outcome struct {
		id   int64
		code int
	}
	done := make(chan outcome, 2)
	hold, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer hold.Rollback(ctx)
	var holder int
	if err = hold.QueryRow(ctx, "SELECT pg_backend_pid() FROM (SELECT pg_advisory_xact_lock(hashtextextended('chatnet:story-highlights:' || $1::bigint::text,0))) locked", owner).Scan(&holder); err != nil {
		t.Fatal(err)
	}
	for i, storyID := range []int64{first, second} {
		actor := i * 4
		go func() {
			r := httptest.NewRequest("PUT", fmt.Sprintf("/api/stories/%d/highlight", storyID), strings.NewReader(`{"title":"Last slot"}`)).WithContext(ctx)
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, r)
			done <- outcome{storyID, w.Code}
		}()
	}
	deadline := time.Now().Add(5 * time.Second)
	for {
		var waiters, direct int
		if err = db.QueryRow(ctx, "SELECT count(*),count(*) FILTER (WHERE $1::int=ANY(pg_blocking_pids(pid))) FROM pg_stat_activity WHERE query LIKE 'SELECT pg_advisory_xact_lock(hashtextextended(%' AND cardinality(pg_blocking_pids(pid))>0", holder).Scan(&waiters, &direct); err != nil {
			t.Fatal(err)
		}
		if waiters == 2 && direct > 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("both requests did not reach highlight lock")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err = hold.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	var won, lost int64
	for range 2 {
		select {
		case r := <-done:
			switch r.code {
			case 204:
				won = r.id
			case 409:
				lost = r.id
			default:
				t.Fatalf("unexpected concurrent status %d", r.code)
			}
		case <-ctx.Done():
			t.Fatal("highlight request timeout")
		}
	}
	if won == 0 || lost == 0 {
		t.Fatal("expected one success and one conflict")
	}
	maxTitle := strings.Repeat("🌍", 40)
	call(4, "PUT", fmt.Sprintf("/api/stories/%d/highlight", won), fmt.Sprintf(`{"title":%q}`, maxTitle), 204)
	call(0, "PUT", fmt.Sprintf("/api/stories/%d/highlight", lost), `{"title":"Extra"}`, 409)
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM stories WHERE user_id=$1 AND highlight_title IS NOT NULL", owner).Scan(&count); err != nil || count != 100 {
		t.Fatal("highlight capacity violated", err)
	}
	for _, actor := range []int{0, 1, 4} {
		out := read(actor, list)
		found := false
		for _, item := range out {
			if item.ID == lost {
				t.Fatal("losing story got pinned")
			}
			if item.ID == won && item.Title == maxTitle {
				found = true
			}
		}
		if len(out) != 100 || !found {
			t.Fatalf("actor %d missing updated highlight", actor)
		}
	}
	for _, actor := range []int{2, 3} {
		if len(read(actor, list)) != 0 {
			t.Fatal("private list leaked")
		}
	}
	before = snapshot()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before {
		t.Fatal("migration replay changed highlights")
	}
	t.Run("historical_mixed_media_order_and_retention", func(t *testing.T) {
		created := time.Date(2025, 6, 1, 12, 0, 0, 0, time.UTC)
		expired := created.Add(24 * time.Hour)
		var video, image, text int64
		media := []struct {
			id         *int64
			attachment mediax.Attachment
			title      string
		}{
			{&image, mediax.Attachment{StorageRef: "fixture/highlight.png", Name: "Hồ Tây.png", ContentType: "image/png", SizeBytes: 123, Kind: "image"}, "Ảnh"},
			{&video, mediax.Attachment{StorageRef: "fixture/highlight.mp4", Name: "Hà Nội.mp4", ContentType: "video/mp4", SizeBytes: 456, Kind: "video"}, "Video"},
		}
		for _, m := range media {
			a := m.attachment
			if err := db.QueryRow(ctx, `INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind,created_at,expires_at,highlight_title)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`, owner, a.StorageRef, a.Name, a.ContentType, a.SizeBytes, a.Kind, created, expired, m.title).Scan(m.id); err != nil {
				t.Fatal(err)
			}
		}
		if err := db.QueryRow(ctx, `INSERT INTO stories(user_id,kind,text_content,text_background,created_at,expires_at,highlight_title)
 VALUES($1,'text','Bình minh 🌅','berry',$2,$3,'Kỷ niệm') RETURNING id`, owner, created, expired).Scan(&text); err != nil {
			t.Fatal(err)
		}
		// Make room in the existing full fixture without changing the highlighted media.
		exec("UPDATE stories SET highlight_title=NULL WHERE id IN (SELECT id FROM stories WHERE user_id=$1 AND highlight_title LIKE 'existing-%' ORDER BY id LIMIT 3)", owner)
		var expected []int64
		rows, err := db.Query(ctx, "SELECT id FROM stories WHERE user_id=$1 AND highlight_title IS NOT NULL ORDER BY created_at DESC,id DESC", owner)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		for rows.Next() {
			var id int64
			if err := rows.Scan(&id); err != nil {
				t.Fatal(err)
			}
			expected = append(expected, id)
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
		rows.Close()
		if len(expected) != 100 || !reflect.DeepEqual(expected[97:], []int64{text, video, image}) {
			t.Fatalf("invalid historical fixture order: %v", expected)
		}
		exec("DELETE FROM stories WHERE user_id=$1 AND highlight_title IS NULL AND expires_at<=NOW()", owner)
		before := snapshot()
		for _, actor := range []int{0, 4, 1} {
			out := read(actor, list)
			if len(out) != len(expected) {
				t.Fatalf("actor %d: got %d highlights", actor, len(out))
			}
			for i, item := range out {
				if item.ID != expected[i] {
					t.Fatalf("actor %d order %d: got %d want %d", actor, i, item.ID, expected[i])
				}
			}
			for i, item := range out[97:] {
				if !item.CreatedAt.Equal(created) || !item.ExpiresAt.Equal(expired) || item.Author != names[0] {
					t.Fatalf("historical timestamps or author changed: %+v", item)
				}
				if i == 0 {
					if item.Attachment != nil || item.Text != "Bình minh 🌅" || item.Background != "berry" || item.Title != "Kỷ niệm" {
						t.Fatalf("text highlight changed: %+v", item)
					}
				} else {
					m := media[2-i]
					if item.Attachment == nil || *item.Attachment != m.attachment || item.Title != m.title {
						t.Fatalf("media highlight changed: %+v", item)
					}
				}
			}
		}
		// The live story list must not display expired highlights or remove them.
		var live []story
		if err := json.Unmarshal(call(4, "GET", "/api/stories?includeText=true", "", 200).Body.Bytes(), &live); err != nil {
			t.Fatal(err)
		}
		for _, item := range live {
			if item.ID == text || item.ID == image || item.ID == video {
				t.Fatal("expired highlight appeared in live stories")
			}
		}
		if snapshot() != before {
			t.Fatal("reading live stories changed retained data")
		}
	})
}
