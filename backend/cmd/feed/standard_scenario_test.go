package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
)

const standardScenarioDir = "testdata/standard-scenario-v1"

type standardScenario struct {
	Version                                                   int
	Actors                                                    []struct{ Key, Username, DisplayName string }
	FriendAccepted, FriendPending, Blocks, HiddenStoryViewers [][2]string
	Community                                                 struct {
		Key, Title, Owner string
		Members           []string
	}
	Media []struct{ Key, File, MIME, Kind string }
	Posts []struct {
		Key, Author, Visibility, Content, State, Community string
		Media, DetailTo                                    []string
	}
	Reposts []struct {
		Key, Author, Source, Kind, Content string
		DetailTo                           []string
	}
	Stories []struct {
		Key, Author, Kind, Text, Media, State string
		VisibleTo                             []string
	}
	Interactions           []struct{ Type, Actor, Post, Key, Parent, Text, Emoji, Story string }
	ExpectedOwnerVideoFeed []string
}

// This small scenario exercises real HTTP handlers against a disposable
// migrated schema and original local media. It is deliberately separate from
// the large-volume benchmarks and the public-schema sample-data command.
func TestStandardFeedScenarioIntegration(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join(standardScenarioDir, "standard-scenario-v1.json"))
	if err != nil {
		t.Fatal(err)
	}
	var data standardScenario
	if err := json.Unmarshal(raw, &data); err != nil {
		t.Fatal(err)
	}
	if data.Version != 1 || len(data.Actors) != 6 || len(data.Posts) != 12 || len(data.Reposts) != 3 || len(data.Stories) != 5 || len(data.Interactions) != 7 {
		t.Fatal("incomplete standard scenario")
	}
	db := newVolumeFixturePool(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	exec := func(t *testing.T, q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	id := func(t *testing.T, q string, args ...any) int64 {
		t.Helper()
		var n int64
		if err := db.QueryRow(ctx, q, args...).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	const secret = "standard-scenario-local-fixture"
	actors := map[string]int64{}
	tokens := map[string]string{}
	usernames := map[string]string{}
	for _, a := range data.Actors {
		actors[a.Key] = id(t, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", a.Username+"@example.invalid", a.Username, a.DisplayName)
		usernames[a.Key] = a.Username
		token, err := authx.Sign(secret, actors[a.Key], a.Username, a.DisplayName)
		if err != nil {
			t.Fatal(err)
		}
		tokens[a.Key] = token
	}
	for _, status := range []struct {
		name  string
		pairs [][2]string
	}{{"accepted", data.FriendAccepted}, {"pending", data.FriendPending}} {
		for _, p := range status.pairs {
			exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,$3)", actors[p[0]], actors[p[1]], status.name)
		}
	}
	for _, p := range data.Blocks {
		exec(t, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", actors[p[0]], actors[p[1]])
	}
	for _, p := range data.HiddenStoryViewers {
		exec(t, "INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", actors[p[0]], actors[p[1]])
	}
	community := id(t, "INSERT INTO conversations(type,name,created_by) VALUES('group',$1,$2) RETURNING id", data.Community.Title, actors[data.Community.Owner])
	for _, member := range data.Community.Members {
		exec(t, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", community, actors[member])
	}

	type asset struct {
		name, mime, kind string
		body             []byte
	}
	assets := map[string]asset{}
	for _, m := range data.Media {
		b, err := os.ReadFile(filepath.Join(standardScenarioDir, m.File))
		if err != nil {
			t.Fatal(err)
		}
		assets[m.Key] = asset{m.File, m.MIME, m.Kind, b}
	}
	objects := map[string]asset{}
	attachments := func(actor, scope, key string, names []string) []mediax.AttachmentInput {
		result := make([]mediax.AttachmentInput, 0, len(names))
		for _, name := range names {
			a, ok := assets[name]
			if !ok {
				t.Fatalf("unknown asset %s", name)
			}
			object := fmt.Sprintf("chatnet/%s/%d/%s-%s", scope, actors[actor], key, a.name)
			objects["/fixture/"+object] = a
			result = append(result, mediax.AttachmentInput{StorageRef: "s3://fixture/" + object, Name: a.name, ContentType: a.mime, Kind: a.kind, SizeBytes: int64(len(a.body))})
		}
		return result
	}
	// Build the immutable storage catalogue before starting the HTTP server.
	postMedia := map[string][]mediax.AttachmentInput{}
	storyMedia := map[string]mediax.AttachmentInput{}
	for _, p := range data.Posts {
		postMedia[p.Key] = attachments(p.Author, "feed", p.Key, p.Media)
	}
	for _, st := range data.Stories {
		if st.Media != "" {
			storyMedia[st.Key] = attachments(st.Author, "story", st.Key, []string{st.Media})[0]
		}
	}
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		a, ok := objects[r.URL.Path]
		if !ok {
			http.NotFound(w, r)
			return
		}
		if r.Method != http.MethodHead && r.Method != http.MethodGet {
			t.Error("unexpected fixture storage method")
			w.WriteHeader(405)
			return
		}
		w.Header().Set("Content-Type", a.mime)
		http.ServeContent(w, r, a.name, time.Time{}, bytes.NewReader(a.body))
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "MEDIA_PUBLIC_ORIGIN": "https://media.example.invalid"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, storage: objectstore.NewFromEnv(), jwtSecret: secret}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"POST /api/posts": s.create, "GET /api/posts": s.list, "GET /api/posts/{id}": s.detailPost,
		"POST /api/posts/{id}/repost": s.createRepost, "PUT /api/posts/{id}/archive": s.setPostArchive,
		"POST /api/posts/{id}/comments": s.addComment, "POST /api/posts/{id}/reactions": s.react, "POST /api/posts/{id}/save": s.toggleSave,
		"POST /api/stories": s.createStory, "GET /api/stories": s.listStories, "PUT /api/stories/{id}/view": s.recordStoryView, "PUT /api/stories/{id}/like": s.changeStoryLike,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	mux.HandleFunc("GET /api/stories/{id}/media", s.serveStoryMedia)
	call := func(t *testing.T, actor, method, path, key string, body any, status int) []byte {
		t.Helper()
		b, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(b)).WithContext(ctx)
		if body == nil {
			r = httptest.NewRequest(method, path, nil).WithContext(ctx)
		}
		if actor != "" {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		if key != "" {
			r.Header.Set("Idempotency-Key", "standard_scenario_"+key)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s %s: got %d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	decode := func(t *testing.T, b []byte, v any) {
		t.Helper()
		if err := json.Unmarshal(b, v); err != nil {
			t.Fatal(err)
		}
	}
	postIDs, storyIDs, commentIDs := map[string]int64{}, map[string]int64{}, map[string]int64{}
	postPath := func(key string) string { return fmt.Sprintf("/api/posts/%d", postIDs[key]) }
	storyPath := func(key string) string { return fmt.Sprintf("/api/stories/%d", storyIDs[key]) }
	location := map[string]any{"latitude": 11.94, "longitude": 108.43, "accuracy": 20, "capturedAt": time.Now().UTC()}
	for _, p := range data.Posts {
		body := map[string]any{"content": p.Content, "visibility": p.Visibility, "attachments": postMedia[p.Key], "publishLocation": location}
		if p.Community != "" {
			body["communityId"] = community
		}
		var created, replay post
		decode(t, call(t, p.Author, "POST", "/api/posts", p.Key, body, 201), &created)
		postIDs[p.Key] = created.ID
		if created.ID <= 0 || created.Content != p.Content || created.Author != usernames[p.Author] || len(created.Attachments) != len(p.Media) {
			t.Fatalf("bad create %s: %+v", p.Key, created)
		}
		for i, m := range p.Media {
			a := assets[m]
			got := created.Attachments[i]
			if got.Kind != a.kind || got.ContentType != a.mime || got.SizeBytes != int64(len(a.body)) {
				t.Fatalf("media mismatch %s", p.Key)
			}
		}
		decode(t, call(t, p.Author, "POST", "/api/posts", p.Key, body, 201), &replay)
		if created.ID != replay.ID {
			t.Fatal("post replay duplicated", p.Key)
		}
		body["content"] = p.Content + " changed"
		call(t, p.Author, "POST", "/api/posts", p.Key, body, 409)
		if p.State == "removed" {
			exec(t, "UPDATE posts SET moderation_removed_at=NOW() WHERE id=$1", created.ID)
		}
	}
	for _, r := range data.Reposts {
		body := map[string]string{"kind": r.Kind, "content": r.Content}
		call(t, r.Author, "POST", postPath(r.Source)+"/repost", "", body, 201)
		postIDs[r.Key] = id(t, "SELECT id FROM posts WHERE user_id=$1 AND repost_of=$2 AND repost_kind=$3", actors[r.Author], postIDs[r.Source], r.Kind)
		if r.Kind == "quick" {
			call(t, r.Author, "POST", postPath(r.Source)+"/repost", "", body, 200)
		}
	}
	for _, p := range data.Posts {
		if p.State == "archive_after_repost" {
			call(t, p.Author, "PUT", postPath(p.Key)+"/archive", "", map[string]bool{"archived": true}, 200)
		}
	}
	for _, st := range data.Stories {
		body := map[string]any{"text": st.Text, "background": "teal"}
		if st.Media != "" {
			body = map[string]any{"attachment": storyMedia[st.Key]}
		}
		var created, replay story
		decode(t, call(t, st.Author, "POST", "/api/stories", st.Key, body, 201), &created)
		storyIDs[st.Key] = created.ID
		if created.ID <= 0 || created.Author != usernames[st.Author] || created.ExpiresAt.Sub(created.CreatedAt) != 24*time.Hour {
			t.Fatalf("bad story %s: %+v", st.Key, created)
		}
		if st.Media != "" {
			a := assets[st.Media]
			if created.Attachment == nil || created.Attachment.Kind != a.kind || created.Attachment.ContentType != a.mime || created.Attachment.SizeBytes != int64(len(a.body)) {
				t.Fatal("story media mismatch", st.Key)
			}
		} else if created.Text != st.Text {
			t.Fatal("story text mismatch", st.Key)
		}
		decode(t, call(t, st.Author, "POST", "/api/stories", st.Key, body, 201), &replay)
		if created.ID != replay.ID {
			t.Fatal("story replay duplicated", st.Key)
		}
		call(t, st.Author, "POST", "/api/stories", st.Key,
			map[string]any{"text": "QA changed", "background": "teal"}, 409)
		if st.State == "expired" {
			exec(t, "UPDATE stories SET expires_at=NOW()-interval '1 hour' WHERE id=$1", created.ID)
		}
		if st.State == "removed" {
			exec(t, "UPDATE stories SET moderation_removed_at=NOW() WHERE id=$1", created.ID)
		}
	}
	for _, i := range data.Interactions {
		switch i.Type {
		case "comment", "reply":
			body := map[string]any{"content": i.Text}
			if i.Parent != "" {
				body["parentId"] = commentIDs[i.Parent]
			}
			call(t, i.Actor, "POST", postPath(i.Post)+"/comments", i.Key, body, 201)
			call(t, i.Actor, "POST", postPath(i.Post)+"/comments", i.Key, body, 201)
			commentIDs[i.Key] = id(t, "SELECT id FROM comments WHERE post_id=$1 AND user_id=$2 AND content=$3", postIDs[i.Post], actors[i.Actor], i.Text)
		case "reaction":
			call(t, i.Actor, "POST", postPath(i.Post)+"/reactions", "", map[string]string{"emoji": i.Emoji}, 200)
		case "save":
			call(t, i.Actor, "POST", postPath(i.Post)+"/save", "", nil, 200)
		case "story_view":
			call(t, i.Actor, "PUT", storyPath(i.Story)+"/view", "", nil, 204)
			call(t, i.Actor, "PUT", storyPath(i.Story)+"/view", "", nil, 204)
		case "story_like":
			call(t, i.Actor, "PUT", storyPath(i.Story)+"/like", "", nil, 204)
		default:
			t.Fatal("unknown interaction", i.Type)
		}
	}
	// The same scenario must remain readable after reapplying migrations.
	// This checks current-version replay, not a historical-schema upgrade.
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	t.Run("post audience", func(t *testing.T) {
		for _, a := range data.Actors {
			for _, p := range data.Posts {
				want := 404
				if slices.Contains(p.DetailTo, a.Key) {
					want = 200
				}
				got := call(t, a.Key, "GET", postPath(p.Key), "", nil, want)
				if want == 200 {
					var item post
					decode(t, got, &item)
					if item.ID != postIDs[p.Key] || item.Content != p.Content || item.Author != usernames[p.Author] {
						t.Fatal("post projection mismatch", p.Key)
					}
				}
			}
			for _, r := range data.Reposts {
				want := 404
				if slices.Contains(r.DetailTo, a.Key) {
					want = 200
				}
				got := call(t, a.Key, "GET", postPath(r.Key), "", nil, want)
				if want == 200 {
					var item post
					decode(t, got, &item)
					if item.ID != postIDs[r.Key] || item.RepostKind != r.Kind || item.Content != r.Content || item.OriginalPost == nil || item.OriginalPost.ID != postIDs[r.Source] {
						t.Fatal("repost projection mismatch", r.Key)
					}
				}
			}
		}
	})
	t.Run("story audience and media", func(t *testing.T) {
		for _, a := range data.Actors {
			for _, modern := range []bool{false, true} {
				var rows []story
				decode(t, call(t, a.Key, "GET", fmt.Sprintf("/api/stories?includeText=%t", modern), "", nil, 200), &rows)
				want := map[int64]bool{}
				for _, st := range data.Stories {
					if slices.Contains(st.VisibleTo, a.Key) && (modern || st.Kind != "text") {
						want[storyIDs[st.Key]] = true
					}
				}
				if len(rows) != len(want) {
					t.Fatalf("stories %s modern=%t got %d want %d", a.Key, modern, len(rows), len(want))
				}
				for _, row := range rows {
					if !want[row.ID] {
						t.Fatal("unexpected/duplicate story", row.ID)
					}
					delete(want, row.ID)
					for _, st := range data.Stories {
						if storyIDs[st.Key] == row.ID && ((st.Media != "") != (row.Attachment != nil) || (st.Kind == "text" && row.Text != st.Text)) {
							t.Fatal("story projection mismatch", st.Key)
						}
					}
					if row.Attachment != nil {
						u, err := url.Parse(row.Attachment.URL)
						if err != nil || u.Host != "media.example.invalid" || !strings.HasSuffix(u.Path, "/media") {
							t.Fatal("unscoped story media")
						}
						for _, st := range data.Stories {
							if storyIDs[st.Key] == row.ID {
								got := call(t, "", "GET", u.RequestURI(), "", nil, 200)
								if !bytes.Equal(got, assets[st.Media].body) {
									t.Fatal("story bytes changed", st.Key)
								}
							}
						}
					}
				}
			}
		}
	})
	t.Run("revoked story capability", func(t *testing.T) {
		var rows []story
		decode(t, call(t, "friend", "GET", "/api/stories?includeText=true", "", nil, 200), &rows)
		var capability string
		for _, row := range rows {
			if row.ID == storyIDs["owner_video"] && row.Attachment != nil {
				u, err := url.Parse(row.Attachment.URL)
				if err != nil {
					t.Fatal(err)
				}
				capability = u.RequestURI()
			}
		}
		if capability == "" {
			t.Fatal("missing pre-revocation media")
		}
		r := httptest.NewRequest("GET", capability, nil).WithContext(ctx)
		r.Header.Set("Range", "bytes=0-15")
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != 206 || !bytes.Equal(w.Body.Bytes(), assets["video"].body[:16]) {
			t.Fatal("incorrect range response", w.Code)
		}
		exec(t, "INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", actors["owner"], actors["friend"])
		call(t, "", "GET", capability, "", nil, 404)
		exec(t, "DELETE FROM story_hidden_viewers WHERE owner_id=$1 AND viewer_id=$2", actors["owner"], actors["friend"])
		call(t, "", "GET", capability, "", nil, 200)
	})
	t.Run("video pages", func(t *testing.T) {
		want := map[int64]bool{}
		for _, k := range data.ExpectedOwnerVideoFeed {
			want[postIDs[k]] = true
		}
		before := int64(0)
		for i := 0; i <= len(data.ExpectedOwnerVideoFeed); i++ {
			var rows []post
			path := "/api/posts?q=qa_standard&media=video&limit=2"
			if before > 0 {
				path += fmt.Sprintf("&before=%d", before)
			}
			decode(t, call(t, "owner", "GET", path, "", nil, 200), &rows)
			if len(rows) == 0 {
				break
			}
			for _, p := range rows {
				if !want[p.ID] {
					t.Fatal("unexpected/duplicate video", p.ID)
				}
				delete(want, p.ID)
			}
			before = rows[len(rows)-1].ID
		}
		if len(want) != 0 {
			t.Fatal("videos missing", want)
		}
	})
	t.Run("denied writes and counts", func(t *testing.T) {
		call(t, "blocked", "POST", postPath("public_text")+"/comments", "", map[string]string{"content": "denied"}, 404)
		call(t, "stranger", "POST", postPath("private_text")+"/repost", "", map[string]string{"kind": "quick"}, 404)
		call(t, "member", "PUT", storyPath("owner_video")+"/view", "", nil, 404)
		call(t, "blocked", "PUT", storyPath("owner_text")+"/like", "", nil, 404)
		call(t, "stranger", "POST", "/api/posts", "community_denied", map[string]any{"content": "denied", "visibility": "private", "communityId": community}, 403)
		call(t, "owner", "POST", "/api/posts", "missing_location", map[string]any{"content": "denied", "visibility": "public"}, 400)
		missing := postMedia["public_video"][0]
		missing.StorageRef = strings.Replace(missing.StorageRef, "public_video", "missing", 1)
		call(t, "owner", "POST", "/api/posts", "missing_media", map[string]any{"visibility": "private", "attachments": []mediax.AttachmentInput{missing}}, 400)
		stolen := postMedia["public_video"]
		call(t, "friend", "POST", "/api/posts", "stolen_media", map[string]any{"content": "denied", "visibility": "private", "attachments": stolen}, 400)
		for _, check := range []struct {
			table string
			want  int64
		}{
			{"posts", 15}, {"post_attachments", 7}, {"comments", 2}, {"post_likes", 2}, {"saved_posts", 1}, {"stories", 4}, {"story_views", 1}, {"story_likes", 1},
		} {
			if got := id(t, "SELECT count(*) FROM "+check.table); got != check.want {
				t.Errorf("%s rows=%d want=%d", check.table, got, check.want)
			}
		}
	})
}
