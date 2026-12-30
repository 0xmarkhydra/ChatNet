package main

import (
	"bytes"
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5"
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
	displayNames := map[string]string{}
	for _, a := range data.Actors {
		actors[a.Key] = id(t, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", a.Username+"@example.invalid", a.Username, a.DisplayName)
		usernames[a.Key] = a.Username
		displayNames[a.Key] = a.DisplayName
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
	videoObject := "/fixture/" + strings.TrimPrefix(storyMedia["owner_video"].StorageRef, "s3://fixture/")
	var videoHeads, videoGets atomic.Int64
	var storageCatalogue atomic.Pointer[map[string]asset]
	storageCatalogue.Store(&objects)
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		a, ok := (*storageCatalogue.Load())[r.URL.Path]
		if !ok {
			http.NotFound(w, r)
			return
		}
		if r.Method != http.MethodHead && r.Method != http.MethodGet {
			t.Error("unexpected fixture storage method")
			w.WriteHeader(405)
			return
		}
		if r.URL.Path == videoObject {
			if r.Method == http.MethodHead {
				videoHeads.Add(1)
			} else {
				videoGets.Add(1)
			}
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
		"DELETE /api/stories/{id}": s.deleteStory, "GET /api/stories/{id}/views": s.listStoryViews, "GET /api/stories/{id}/like": s.getStoryLikes,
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
	durablePosts := map[string]post{}
	checkMedia := func(t *testing.T, key string, got, expected []mediax.Attachment) {
		t.Helper()
		if len(got) != len(expected) {
			t.Fatalf("post %s media count changed", key)
		}
		for i, a := range got {
			e := expected[i]
			// Create responses do not contain the persisted attachment ID.
			if a.ID <= 0 || (e.ID != 0 && a.ID != e.ID) || a.StorageRef != e.StorageRef || a.Name != e.Name || a.Kind != e.Kind || a.ContentType != e.ContentType || a.SizeBytes != e.SizeBytes {
				t.Fatalf("post %s attachment %d metadata or order changed", key, i)
			}
		}
	}
	checkPost := func(t *testing.T, key string, got, expected post) {
		t.Helper()
		if got.ID != expected.ID || got.Author != expected.Author || got.AuthorDisplayName != expected.AuthorDisplayName || got.Content != expected.Content || got.Visibility != expected.Visibility || got.Background != expected.Background || !got.CreatedAt.Equal(expected.CreatedAt) || !got.UpdatedAt.Equal(expected.UpdatedAt) || !reflect.DeepEqual(got.CommunityID, expected.CommunityID) || got.CommunityName != expected.CommunityName || !reflect.DeepEqual(got.PublishLocation, expected.PublishLocation) || got.OriginalPost != nil {
			t.Fatalf("post %s durable projection changed", key)
		}
		checkMedia(t, key, got.Attachments, expected.Attachments)
	}
	for _, p := range data.Posts {
		body := map[string]any{"content": p.Content, "visibility": p.Visibility, "attachments": postMedia[p.Key], "publishLocation": location}
		if p.Community != "" {
			body["communityId"] = community
		}
		var created, replay post
		decode(t, call(t, p.Author, "POST", "/api/posts", p.Key, body, 201), &created)
		postIDs[p.Key] = created.ID
		wantVisibility := p.Visibility
		if p.Community != "" {
			wantVisibility = "private"
			if created.CommunityID == nil || *created.CommunityID != community || created.CommunityName != data.Community.Title {
				t.Fatal("community post destination changed")
			}
		} else if created.CommunityID != nil || created.CommunityName != "" {
			t.Fatal("ordinary post has unexpected community")
		}
		if created.ID <= 0 || created.Content != p.Content || created.Author != usernames[p.Author] || created.AuthorDisplayName != displayNames[p.Author] || created.Visibility != wantVisibility || created.CreatedAt.IsZero() || !created.UpdatedAt.Equal(created.CreatedAt) || len(created.Attachments) != len(p.Media) {
			t.Fatalf("bad create %s", p.Key)
		}
		if wantVisibility == "public" {
			l := created.PublishLocation
			if l == nil || l.Latitude == nil || *l.Latitude != 11.94 || l.Longitude == nil || *l.Longitude != 108.43 || l.Accuracy == nil || *l.Accuracy != 20 || !l.CapturedAt.Equal(location["capturedAt"].(time.Time)) {
				t.Fatal("public post location changed")
			}
		} else if created.PublishLocation != nil {
			t.Fatal("non-public post has unexpected location")
		}
		for i, m := range p.Media {
			a := assets[m]
			got := created.Attachments[i]
			if got.Kind != a.kind || got.ContentType != a.mime || got.SizeBytes != int64(len(a.body)) || got.StorageRef != postMedia[p.Key][i].StorageRef || got.Name != a.name {
				t.Fatalf("media mismatch %s", p.Key)
			}
		}
		decode(t, call(t, p.Author, "POST", "/api/posts", p.Key, body, 201), &replay)
		checkPost(t, p.Key, replay, created)
		durablePosts[p.Key] = replay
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
	// The scenario owns its migrated schema, so the snapshot covers every story
	// and related receipt/interaction, not just the row under test.
	storySnapshot := func(t *testing.T, excluded int64) string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
		 'stories',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY id),'[]') FROM stories s WHERE id<>$1),
		 'receipts',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY user_id,operation,idempotency_key),'[]') FROM feed_create_receipts r),
		 'views',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY story_id,user_id),'[]') FROM story_views v WHERE story_id<>$1),
		 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY story_id,user_id),'[]') FROM story_likes l WHERE story_id<>$1))::text`, excluded).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	faultStoryCommit := func(t *testing.T, event, predicate string) {
		t.Helper()
		ident := pgx.Identifier{"fixture_story_commit_fault"}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture story commit fault'; END $$")
		cleanup := func(query string) {
			t.Cleanup(func() {
				c, stop := context.WithTimeout(context.Background(), 5*time.Second)
				defer stop()
				if _, err := db.Exec(c, query); err != nil {
					t.Error(err)
				}
			})
		}
		cleanup("DROP FUNCTION " + ident + "()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON stories DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, predicate, ident))
		cleanup("DROP TRIGGER " + ident + " ON stories")
	}
	// Fictional metadata only; no audio is uploaded or requested from a provider.
	storyTracks := map[string]*storyMusic{
		"owner_text":  {Provider: "jamendo", TrackID: strings.Repeat("9", 20), Title: strings.Repeat("界", 200), Artist: strings.Repeat("旅", 200), Start: 86399, Duration: 1},
		"owner_video": {Provider: "jamendo", TrackID: "987654321", Title: "Bản thử 日本", Artist: "Fixture artist", Start: 12.75, Duration: 30.25},
	}
	beforeInvalidMusic := storySnapshot(t, 0)
	for _, tc := range []struct {
		mutate func(*storyMusic)
	}{
		{func(m *storyMusic) { m.Title = strings.Repeat("界", 201) }},
		{func(m *storyMusic) { m.Artist = strings.Repeat("旅", 201) }},
		{func(m *storyMusic) { m.Title = "　 " }},
		{func(m *storyMusic) { m.TrackID = strings.Repeat("9", 21) }},
		{func(m *storyMusic) { m.Start = -0.001 }},
		{func(m *storyMusic) { m.Start, m.Duration = 86399.001, 1 }},
		{func(m *storyMusic) { m.Duration = 300.001 }},
		{func(m *storyMusic) { m.Duration = 0.999 }},
	} {
		invalid := *storyTracks["owner_video"]
		tc.mutate(&invalid)
		call(t, "owner", "POST", "/api/stories", "invalid_story_music", map[string]any{"text": "Synthetic metadata", "background": "teal", "music": invalid}, 400)
		if storySnapshot(t, 0) != beforeInvalidMusic {
			t.Fatal("invalid Story metadata changed durable rows or receipt")
		}
	}
	for _, st := range data.Stories {
		body := map[string]any{"text": st.Text, "background": "teal"}
		if st.Media != "" {
			body = map[string]any{"attachment": storyMedia[st.Key]}
		}
		if track := storyTracks[st.Key]; track != nil {
			body["music"] = track
		}
		if st.Key == "owner_video" || st.Key == "owner_text" {
			before := storySnapshot(t, 0)
			heads := videoHeads.Load()
			t.Run(st.Key+" create commit failure", func(t *testing.T) {
				faultStoryCommit(t, "INSERT", fmt.Sprintf("NEW.user_id=%d AND NEW.kind='%s'", actors[st.Author], st.Kind))
				call(t, st.Author, "POST", "/api/stories", st.Key, body, 503)
				if storySnapshot(t, 0) != before {
					t.Fatal("failed Story create changed durable rows or receipt")
				}
				wantHeads := heads
				if st.Kind == "video" {
					wantHeads++
				}
				if videoHeads.Load() != wantHeads {
					t.Fatal("unexpected video validation cost on failed create")
				}
			})
			if t.Failed() {
				return
			}
		}
		var created, replay story
		headsBeforeCreate := videoHeads.Load()
		decode(t, call(t, st.Author, "POST", "/api/stories", st.Key, body, 201), &created)
		storyIDs[st.Key] = created.ID
		if !reflect.DeepEqual(created.Music, storyTracks[st.Key]) {
			t.Fatal("created Story metadata mismatch", st.Key)
		}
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
		if created.ID != replay.ID || !reflect.DeepEqual(replay.Music, storyTracks[st.Key]) {
			t.Fatal("story replay duplicated or changed metadata", st.Key)
		}
		if track := storyTracks[st.Key]; track != nil {
			changed := *track
			changed.Title = "Different synthetic label"
			before := storySnapshot(t, 0)
			body["music"] = &changed
			call(t, st.Author, "POST", "/api/stories", st.Key, body, 409)
			body["music"] = track
			if storySnapshot(t, 0) != before {
				t.Fatal("metadata conflict changed durable story", st.Key)
			}
			var stored *storyMusic
			if err := db.QueryRow(ctx, "SELECT music FROM stories WHERE id=$1", created.ID).Scan(&stored); err != nil || !reflect.DeepEqual(stored, track) {
				t.Fatalf("stored story metadata mismatch %s: %v", st.Key, err)
			}
		}
		call(t, st.Author, "POST", "/api/stories", st.Key,
			map[string]any{"text": "QA changed", "background": "teal"}, 409)
		if st.Key == "owner_video" {
			// A legacy client changes the local attachment ID and presigned URL
			// on retry; the durable digest must ignore both transient fields.
			encoded, err := json.Marshal(storyMedia[st.Key])
			if err != nil {
				t.Fatal(err)
			}
			var legacy map[string]any
			decode(t, encoded, &legacy)
			legacy["id"] = 987
			legacy["url"] = "https://unused.example.invalid/expired-fixture"
			beforeReplay := storySnapshot(t, 0)
			decode(t, call(t, st.Author, "POST", "/api/stories", st.Key, map[string]any{"attachment": legacy, "music": storyTracks[st.Key]}, 201), &replay)
			if replay.ID != created.ID || !reflect.DeepEqual(replay.Music, storyTracks[st.Key]) || storySnapshot(t, 0) != beforeReplay || videoHeads.Load() != headsBeforeCreate+1 {
				t.Fatal("video retry revalidated storage or changed durable story")
			}
		}
		if st.State == "expired" {
			exec(t, "UPDATE stories SET expires_at=NOW()-interval '1 hour' WHERE id=$1", created.ID)
		}
		if st.State == "removed" {
			exec(t, "UPDATE stories SET moderation_removed_at=NOW() WHERE id=$1", created.ID)
		}
	}
	commentSnapshots := map[string][]comment{}
	reactionOwners := map[string]map[string]string{}
	savedBy := map[string]string{}
	checkEngagement := func(t *testing.T, actor, key string, got post) {
		t.Helper()
		comments := commentSnapshots[key]
		if got.ID != postIDs[key] || len(got.Comments) != len(comments) {
			t.Fatal("post comment count mismatch", key)
		}
		for i, want := range comments {
			if !reflect.DeepEqual(got.Comments[i], want) {
				t.Fatal("comment identity, parent or metadata changed", key, i)
			}
		}
		owners := reactionOwners[key]
		counts := map[string]int{}
		for _, emoji := range owners {
			counts[emoji]++
		}
		if got.Likes != len(owners) || got.MyReaction != owners[actor] || got.Liked != (owners[actor] != "") || len(got.Reactions) != len(counts) || got.Saved != (savedBy[key] == actor) {
			t.Fatal("post interaction state mismatch", key)
		}
		for _, reaction := range got.Reactions {
			if n, ok := counts[reaction.Emoji]; !ok || n != reaction.Count {
				t.Fatal("reaction count mismatch", key)
			}
			delete(counts, reaction.Emoji)
		}
	}
	for _, i := range data.Interactions {
		switch i.Type {
		case "comment", "reply":
			body := map[string]any{"content": i.Text}
			if i.Parent != "" {
				body["parentId"] = commentIDs[i.Parent]
			}
			var created, replay post
			decode(t, call(t, i.Actor, "POST", postPath(i.Post)+"/comments", i.Key, body, 201), &created)
			commentIDs[i.Key] = id(t, "SELECT id FROM comments WHERE post_id=$1 AND user_id=$2 AND content=$3", postIDs[i.Post], actors[i.Actor], i.Text)
			if len(created.Comments) != len(commentSnapshots[i.Post])+1 {
				t.Fatal("comment create changed thread cardinality", i.Key)
			}
			c := created.Comments[len(created.Comments)-1]
			var parent *int64
			if i.Parent != "" {
				parentID := commentIDs[i.Parent]
				parent = &parentID
			}
			if c.ID != commentIDs[i.Key] || c.ID <= 0 || c.Author != usernames[i.Actor] || c.AuthorDisplayName != displayNames[i.Actor] || c.Content != i.Text || !reflect.DeepEqual(c.ParentID, parent) || c.CreatedAt.IsZero() || len(c.Attachments) != 0 || c.Likes != 0 || c.Liked {
				t.Fatal("comment creation metadata mismatch", i.Key)
			}
			commentSnapshots[i.Post] = append(commentSnapshots[i.Post], c)
			checkEngagement(t, i.Actor, i.Post, created)
			decode(t, call(t, i.Actor, "POST", postPath(i.Post)+"/comments", i.Key, body, 201), &replay)
			checkEngagement(t, i.Actor, i.Post, replay)
		case "reaction":
			var got post
			decode(t, call(t, i.Actor, "POST", postPath(i.Post)+"/reactions", "", map[string]string{"emoji": i.Emoji}, 200), &got)
			if reactionOwners[i.Post] == nil {
				reactionOwners[i.Post] = map[string]string{}
			}
			reactionOwners[i.Post][i.Actor] = i.Emoji
			checkEngagement(t, i.Actor, i.Post, got)
		case "save":
			var got post
			decode(t, call(t, i.Actor, "POST", postPath(i.Post)+"/save", "", nil, 200), &got)
			savedBy[i.Post] = i.Actor
			checkEngagement(t, i.Actor, i.Post, got)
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
					checkPost(t, p.Key, item, durablePosts[p.Key])
					checkEngagement(t, a.Key, p.Key, item)
					if item.Archived != (p.State == "archive_after_repost") {
						t.Fatal("archive state changed", p.Key)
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
					source := durablePosts[r.Source]
					if item.ID != postIDs[r.Key] || item.Author != usernames[r.Author] || item.AuthorDisplayName != displayNames[r.Author] || item.RepostKind != r.Kind || item.Content != r.Content || item.OriginalPost == nil || item.OriginalPost.ID != source.ID || item.OriginalPost.Content != source.Content || item.OriginalPost.Author != source.Author || item.OriginalPost.AuthorDisplayName != source.AuthorDisplayName {
						t.Fatal("repost projection mismatch", r.Key)
					}
					checkMedia(t, r.Source, item.OriginalPost.Attachments, source.Attachments)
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
						if storyIDs[st.Key] == row.ID && ((st.Media != "") != (row.Attachment != nil) || (st.Kind == "text" && row.Text != st.Text) || !reflect.DeepEqual(row.Music, storyTracks[st.Key])) {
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
	t.Run("restore media bytes from verified local backup", func(t *testing.T) {
		// Back up the fixture's complete object catalogue by immutable key.
		// The simulated storage service is never pointed at a real bucket.
		dir := t.TempDir()
		digests := make(map[string][32]byte, len(objects))
		backupPaths := make(map[string]string, len(objects))
		for key, a := range objects {
			path := filepath.Join(dir, fmt.Sprintf("%x", sha256.Sum256([]byte(key))))
			if err := os.WriteFile(path, a.body, 0600); err != nil {
				t.Fatal(err)
			}
			backupPaths[key], digests[key] = path, sha256.Sum256(a.body)
		}
		var rows []story
		decode(t, call(t, "friend", "GET", "/api/stories?includeText=true", "", nil, 200), &rows)
		capabilities := map[string]string{}
		for _, row := range rows {
			for _, key := range []string{"owner_video", "friend_image_story"} {
				if row.ID == storyIDs[key] && row.Attachment != nil {
					u, err := url.Parse(row.Attachment.URL)
					if err != nil {
						t.Fatal(err)
					}
					capabilities[key] = u.RequestURI()
				}
			}
		}
		if len(capabilities) != 2 {
			t.Fatal("missing image/video capabilities")
		}
		before := storySnapshot(t, 0)
		empty := map[string]asset{}
		storageCatalogue.Store(&empty)
		nextCatalogue := &objects
		defer func() { storageCatalogue.Store(nextCatalogue) }()
		for _, capability := range capabilities {
			call(t, "", "GET", capability, "", nil, 502)
		}
		// Restore into a separate map; never install a partially verified catalogue.
		restore := func() (map[string]asset, error) {
			result := make(map[string]asset, len(objects))
			for key, original := range objects {
				body, err := os.ReadFile(backupPaths[key])
				if err != nil || sha256.Sum256(body) != digests[key] {
					return nil, fmt.Errorf("fixture media backup checksum mismatch")
				}
				original.body = body
				result[key] = original
			}
			return result, nil
		}
		corrupt := bytes.Clone(objects[videoObject].body)
		corrupt[0] ^= 1
		if err := os.WriteFile(backupPaths[videoObject], corrupt, 0600); err != nil {
			t.Fatal(err)
		}
		if result, err := restore(); err == nil || result != nil {
			t.Fatal("corrupted backup accepted")
		}
		call(t, "", "GET", capabilities["owner_video"], "", nil, 502)
		if err := os.WriteFile(backupPaths[videoObject], objects[videoObject].body, 0600); err != nil {
			t.Fatal(err)
		}
		restored, err := restore()
		if err != nil || len(restored) != len(objects) {
			t.Fatal("complete media restore failed", err)
		}
		storageCatalogue.Store(&restored)
		for key, capability := range capabilities {
			want := assets["image"].body
			if key == "owner_video" {
				want = assets["video"].body
			}
			if got := call(t, "", "GET", capability, "", nil, 200); !bytes.Equal(got, want) {
				t.Fatal("restored story bytes differ", key)
			}
		}
		r := httptest.NewRequest("GET", capabilities["owner_video"], nil).WithContext(ctx)
		r.Header.Set("Range", "bytes=0-15")
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != 206 || !bytes.Equal(w.Body.Bytes(), assets["video"].body[:16]) {
			t.Fatal("restored video range differs", w.Code)
		}
		if storySnapshot(t, 0) != before {
			t.Fatal("storage loss or restoration changed durable story state")
		}
		// Subsequent audience revocation checks use the restored object bytes.
		nextCatalogue = &restored
		t.Logf("verified %d object backups, rejected corrupted video and restored image/video HTTP bytes", len(restored))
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
		want := make([]int64, 0, len(data.ExpectedOwnerVideoFeed))
		for _, k := range data.ExpectedOwnerVideoFeed {
			want = append(want, postIDs[k])
		}
		slices.Sort(want)
		slices.Reverse(want)
		// The expected sequence comes from the fixture's known post IDs, not
		// from another list response. Different page sizes must partition it
		// identically, including the mixed-media post and both reposts.
		for _, limit := range []int{1, 2, 3, 100} {
			base := fmt.Sprintf("/api/posts?q=qa_standard&media=video&limit=%d", limit)
			path := base
			for offset := 0; offset < len(want); {
				var rows []post
				decode(t, call(t, "owner", "GET", path, "", nil, 200), &rows)
				end := min(offset+limit, len(want))
				if len(rows) != end-offset {
					t.Fatalf("limit %d offset %d got %d want %d", limit, offset, len(rows), end-offset)
				}
				for i, p := range rows {
					if p.ID != want[offset+i] || p.Saved != (p.ID == postIDs["stranger_video"]) {
						t.Fatalf("limit %d position %d: unexpected post or saved state", limit, offset+i)
					}
					for _, original := range data.Posts {
						if p.ID == postIDs[original.Key] {
							checkPost(t, original.Key, p, durablePosts[original.Key])
						}
					}
					for _, repost := range data.Reposts {
						if p.ID == postIDs[repost.Key] {
							if p.Content != repost.Content || p.Author != usernames[repost.Author] || p.RepostKind != repost.Kind || p.OriginalPost == nil || p.OriginalPost.ID != postIDs[repost.Source] {
								t.Fatal("repost projection changed", repost.Key)
							}
							source := durablePosts[repost.Source]
							if p.OriginalPost.Content != source.Content || p.OriginalPost.Author != source.Author || p.OriginalPost.AuthorDisplayName != source.AuthorDisplayName {
								t.Fatal("original video metadata changed", repost.Source)
							}
							checkMedia(t, repost.Source, p.OriginalPost.Attachments, source.Attachments)
						}
					}
				}
				offset = end
				path = base + fmt.Sprintf("&before=%d", rows[len(rows)-1].ID)
			}
			var rest []post
			decode(t, call(t, "owner", "GET", path, "", nil, 200), &rest)
			if len(rest) != 0 {
				t.Fatalf("limit %d returned extra videos", limit)
			}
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

	if t.Failed() {
		return
	}
	t.Run("video story delete recovery", func(t *testing.T) {
		vid := storyIDs["owner_video"]
		path := storyPath("owner_video")
		// The original scenario records a view already. Add one video reaction
		// after the original census and verify both rows survive rollback.
		call(t, "friend", "PUT", path+"/like", "", map[string]string{"emoji": "👍"}, 204)
		if id(t, "SELECT count(*) FROM story_views WHERE story_id=$1 AND user_id=$2", vid, actors["friend"]) != 1 ||
			id(t, "SELECT count(*) FROM story_likes WHERE story_id=$1 AND user_id=$2 AND emoji='👍'", vid, actors["friend"]) != 1 {
			t.Fatal("video interaction fixture incomplete")
		}
		var rows []story
		decode(t, call(t, "friend", "GET", "/api/stories", "", nil, 200), &rows)
		var capability string
		for _, row := range rows {
			if row.ID == vid && row.Attachment != nil {
				u, err := url.Parse(row.Attachment.URL)
				if err != nil || u.Host != "media.example.invalid" {
					t.Fatal("invalid fixture capability")
				}
				capability = u.RequestURI()
			}
		}
		if capability == "" {
			t.Fatal("missing video capability")
		}
		ownerViews := call(t, "owner", "GET", path+"/views", "", nil, 200)
		friendLike := call(t, "friend", "GET", path+"/like", "", nil, 200)
		before := storySnapshot(t, 0)
		others := storySnapshot(t, vid)
		t.Run("deferred delete fault", func(t *testing.T) {
			faultStoryCommit(t, "DELETE", fmt.Sprintf("OLD.id=%d", vid))
			call(t, "owner", "DELETE", path, "", nil, 500)
			if storySnapshot(t, 0) != before || !bytes.Equal(ownerViews, call(t, "owner", "GET", path+"/views", "", nil, 200)) || !bytes.Equal(friendLike, call(t, "friend", "GET", path+"/like", "", nil, 200)) {
				t.Fatal("failed video delete changed Story, receipt or audience")
			}
			got := call(t, "", "GET", capability, "", nil, 200)
			if !bytes.Equal(got, assets["video"].body) {
				t.Fatal("video bytes changed after rollback")
			}
			r := httptest.NewRequest(http.MethodGet, capability, nil).WithContext(ctx)
			r.Header.Set("Range", "bytes=0-15")
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, r)
			if w.Code != 206 || w.Header().Get("Content-Type") != "video/mp4" || w.Header().Get("Content-Range") != fmt.Sprintf("bytes 0-15/%d", len(assets["video"].body)) || !bytes.Equal(w.Body.Bytes(), assets["video"].body[:16]) {
				t.Fatal("video partial response changed after rollback")
			}
			gets := videoGets.Load()
			call(t, "blocked", "GET", capability, "", nil, 404)
			if videoGets.Load() != gets {
				t.Fatal("denied actor contacted media storage")
			}
		})
		if t.Failed() {
			return
		}
		call(t, "friend", "DELETE", path, "", nil, 404)
		if storySnapshot(t, 0) != before {
			t.Fatal("nonowner changed video")
		}
		call(t, "owner", "DELETE", path, "", nil, 204)
		if storySnapshot(t, vid) != others ||
			id(t, "SELECT count(*) FROM stories WHERE id=$1", vid) != 0 ||
			id(t, "SELECT count(*) FROM story_views WHERE story_id=$1", vid) != 0 ||
			id(t, "SELECT count(*) FROM story_likes WHERE story_id=$1", vid) != 0 ||
			id(t, "SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND operation='story' AND idempotency_key='standard_scenario_owner_video' AND resource_id=$2", actors["owner"], vid) != 1 {
			t.Fatal("delete did not isolate cascade or preserve receipt")
		}
		heads, gets := videoHeads.Load(), videoGets.Load()
		call(t, "owner", "POST", "/api/stories", "owner_video", map[string]any{"attachment": storyMedia["owner_video"], "music": storyTracks["owner_video"]}, 410)
		call(t, "owner", "DELETE", path, "", nil, 404)
		call(t, "", "GET", capability, "", nil, 404)
		call(t, "friend", "PUT", path+"/view", "", nil, 404)
		call(t, "friend", "PUT", path+"/like", "", map[string]string{"emoji": "👍"}, 404)
		call(t, "owner", "GET", path+"/views", "", nil, 404)
		call(t, "owner", "POST", "/api/stories", "expired_story", map[string]any{"text": "QA · Story hết hạn", "background": "teal"}, 410)
		call(t, "owner", "POST", "/api/stories", "removed_story", map[string]any{"text": "QA · Story đã gỡ", "background": "teal"}, 410)
		if storySnapshot(t, vid) != others || videoHeads.Load() != heads || videoGets.Load() != gets {
			t.Fatal("stale retry resurrected data or accessed media storage")
		}
	})
}
