package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
)

func TestStoryPrivacyReplaceCommitRecoveryIntegration(t *testing.T) {
	db := newVolumeFixturePool(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	const secret = "story-privacy-recovery-fixture"
	const privacy = "/api/stories/privacy/hidden-viewers"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	names := []string{"privacy_owner", "privacy_old_hidden", "privacy_new_hidden", "privacy_peer"}
	var users [4]int64
	for i, name := range names {
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	owner, oldHidden, newHidden, peer := users[0], users[1], users[2], users[3]
	var tokens [5]string
	for i, user := range []int64{owner, oldHidden, newHidden, peer, owner} {
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", user, sid)
		var err error
		tokens[i], err = authx.Sign(secret, user, "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	var fetches atomic.Int64
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" || !strings.Contains(r.URL.Path, fmt.Sprintf("/story/%d/", owner)) {
			t.Error("unexpected fixture storage request")
			w.WriteHeader(400)
			return
		}
		fetches.Add(1)
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write([]byte("fixture"))
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "MEDIA_PUBLIC_ORIGIN": "https://media.example.invalid"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	var ids [2]int64
	for i := range ids {
		ref := fmt.Sprintf("s3://fixture/chatnet/story/%d/%s.png", owner, uuid.NewString())
		if err := db.QueryRow(ctx, "INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'fixture.png','image/png',7,'image') RETURNING id", owner, ref).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	exec("UPDATE stories SET expires_at=now()-interval '1 hour',highlight_title='Du lịch' WHERE id=$1", ids[1])
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"GET " + privacy:              s.storyHiddenViewers,
		"PUT " + privacy:              s.storyHiddenViewers,
		"GET /api/stories/references": s.listStoryReferences,
		"GET /api/stories/highlights": s.listStoryHighlights,
		"PUT /api/stories/{id}/view":  s.recordStoryView,
		"PUT /api/stories/{id}/like":  s.changeStoryLike,
		"GET /api/stories/{id}/like":  s.getStoryLikes,
	} {
		mux.Handle(route, authx.SessionMiddleware(secret, db, h))
	}
	mux.HandleFunc("GET /api/stories/{id}/media", s.serveStoryMedia)
	call := func(actor int, method, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor %d %s %s status %d want %d", actor, method, strings.Split(path, "?")[0], w.Code, want)
		}
		return w
	}
	body := func(ids ...int64) string {
		if ids == nil {
			ids = []int64{}
		}
		b, err := json.Marshal(map[string][]int64{"userIds": ids})
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	read := func(actor int) []int64 {
		t.Helper()
		w := call(actor, "GET", privacy, "", 200)
		var p struct {
			IDs []int64 `json:"userIds"`
		}
		if err := json.Unmarshal(w.Body.Bytes(), &p); err != nil || p.IDs == nil || w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("invalid privacy settings", err)
		}
		return p.IDs
	}
	refs := fmt.Sprintf("/api/stories/references?ids=%d,%d", ids[0], ids[1])
	high := "/api/stories/highlights?username=" + names[0]
	ticket := func(actor int, path string, id int64, allowed bool) string {
		t.Helper()
		var stories []story
		w := call(actor, "GET", path, "", 200)
		if err := json.Unmarshal(w.Body.Bytes(), &stories); err != nil {
			t.Fatal(err)
		}
		for _, item := range stories {
			if item.ID != id {
				t.Fatal("unexpected story reference")
			}
			if !allowed || item.Attachment == nil {
				t.Fatal("hidden story leaked or no attachment")
			}
			u, err := url.Parse(item.Attachment.URL)
			if err != nil || u.Host != "media.example.invalid" || u.Query().Get("viewer") != fmt.Sprint(users[actor%4]) {
				t.Fatal("invalid viewer-scoped ticket")
			}
			return u.RequestURI()
		}
		if allowed {
			t.Fatal("visible story missing")
		}
		return ""
	}
	// Obtain tickets before either exclusion, and keep using those exact URLs after replacements.
	var tickets [4][2]string
	for i := range tickets {
		tickets[i] = [2]string{ticket(i, refs, ids[0], true), ticket(i, high, ids[1], true)}
	}
	call(3, "PUT", privacy, body(oldHidden), 200)
	call(0, "PUT", privacy, body(oldHidden), 200)
	base := fmt.Sprintf("/api/stories/%d", ids[0])
	call(2, "PUT", base+"/view", "", 204)
	call(2, "PUT", base+"/like", "", 204)
	snapshot := func() string {
		t.Helper()
		var v string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
		'hidden',(SELECT COALESCE(jsonb_agg(to_jsonb(h) ORDER BY owner_id,viewer_id),'[]') FROM story_hidden_viewers h),
		'stories',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY id),'[]') FROM stories s),
		'views',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY story_id,user_id),'[]') FROM story_views v),
		'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY story_id,user_id),'[]') FROM story_likes l))::text`).Scan(&v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	check := func(hidden ...int64) {
		t.Helper()
		for _, actor := range []int{0, 4} {
			if !slices.Equal(read(actor), hidden) {
				t.Fatal("owner settings diverged across devices")
			}
		}
		if len(read(1)) != 0 || len(read(2)) != 0 || !slices.Equal(read(3), []int64{oldHidden}) {
			t.Fatal("cross-account privacy list changed")
		}
		for i := range tickets {
			allowed := !slices.Contains(hidden, users[i])
			ticket(i, refs, ids[0], allowed)
			ticket(i, high, ids[1], allowed)
			for _, path := range tickets[i] {
				before := fetches.Load()
				if allowed {
					if w := call(-1, "GET", path, "", 200); w.Body.String() != "fixture" || fetches.Load() != before+1 {
						t.Fatal("authorized media bytes not served")
					}
				} else {
					call(-1, "GET", path, "", 404)
					if fetches.Load() != before {
						t.Fatal("hidden media hit storage")
					}
				}
			}
		}
	}
	fault := func(op, request string, prior ...int64) {
		t.Helper()
		before := snapshot()
		exec("CREATE FUNCTION privacy_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture privacy commit fault'; END $$")
		defer exec("DROP FUNCTION privacy_fault()")
		record := "NEW"
		if op == "DELETE" {
			record = "OLD"
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER privacy_fault AFTER %s ON story_hidden_viewers DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.owner_id=%d) EXECUTE FUNCTION privacy_fault()", op, record, owner))
		defer exec("DROP TRIGGER privacy_fault ON story_hidden_viewers")
		call(0, "PUT", privacy, request, 503)
		if snapshot() != before {
			t.Fatal("failed replace changed privacy, story or engagement")
		}
		check(prior...)
	}
	check(oldHidden)
	fault("DELETE", body(newHidden), oldHidden)
	fault("INSERT", body(newHidden), oldHidden)
	call(4, "PUT", privacy, body(newHidden), 200)
	check(newHidden)
	before := snapshot()
	call(2, "GET", base+"/like", "", 404)
	call(2, "PUT", base+"/view", "", 404)
	call(2, "PUT", base+"/like", "", 404)
	if snapshot() != before {
		t.Fatal("excluded viewer changed history")
	}
	fault("DELETE", body(), newHidden)
	call(4, "PUT", privacy, body(), 200)
	check()
	if w := call(2, "GET", base+"/like", "", 200); strings.TrimSpace(w.Body.String()) != `{"liked":true,"emoji":"❤️"}` {
		t.Fatal("restoring visibility lost existing reaction")
	}
	before = snapshot()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before {
		t.Fatal("migration replay changed privacy or story history")
	}
	check()
}
