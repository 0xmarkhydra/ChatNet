package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
)

func TestStoryAudienceCommitRecoveryIntegration(t *testing.T) {
	db := newVolumeFixturePool(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	const secret = "story-audience-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	var users [4]int64
	for i, name := range []string{"audience_owner", "audience_viewer", "audience_peer", "audience_hidden"} {
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	var tokens [5]string
	for i, user := range []int64{users[0], users[1], users[2], users[3], users[1]} {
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
		"PUT /api/stories/{id}/view":    s.recordStoryView,
		"GET /api/stories/{id}/views":   s.listStoryViews,
		"GET /api/stories/{id}/like":    s.getStoryLikes,
		"PUT /api/stories/{id}/like":    s.changeStoryLike,
		"DELETE /api/stories/{id}/like": s.changeStoryLike,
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
			t.Fatalf("actor %d %s %s got %d want %d", actor, method, path, w.Code, want)
		}
		return w
	}
	owner, viewer, peer := users[0], users[1], users[2]
	var id int64
	if err := db.QueryRow(ctx, "INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text','Du lịch 🌍','berry') RETURNING id", owner).Scan(&id); err != nil {
		t.Fatal(err)
	}
	base := fmt.Sprintf("/api/stories/%d", id)
	like, view, audience := base+"/like", base+"/view", base+"/views"
	exec("INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", owner, users[3])
	call(2, "PUT", like, `{"emoji":"😂"}`, 204)
	snapshot := func() string {
		t.Helper()
		var v string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object('story',(SELECT to_jsonb(s) FROM stories s WHERE id=$1),'views',(SELECT COALESCE(jsonb_agg(to_jsonb(v) ORDER BY user_id),'[]') FROM story_views v WHERE story_id=$1),'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY user_id),'[]') FROM story_likes l WHERE story_id=$1))::text`, id).Scan(&v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	type page struct {
		Total   int           `json:"total"`
		Viewers []storyViewer `json:"viewers"`
	}
	read := func() page {
		t.Helper()
		w := call(0, "GET", audience, "", 200)
		var p page
		if err := json.Unmarshal(w.Body.Bytes(), &p); err != nil || p.Viewers == nil || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("invalid audience page", err)
		}
		return p
	}
	readLikes := func(actor int) string {
		t.Helper()
		w := call(actor, "GET", like, "", 200)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("cacheable reaction data")
		}
		return w.Body.String()
	}
	views := func() [5]string {
		t.Helper()
		return [5]string{call(0, "GET", audience, "", 200).Body.String(), readLikes(0), readLikes(1), readLikes(4), readLikes(2)}
	}
	fault := func(table, op, method, path, body string) {
		t.Helper()
		before, prior := snapshot(), views()
		exec("CREATE FUNCTION audience_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture audience commit fault'; END $$")
		defer exec("DROP FUNCTION audience_fault()")
		record := "NEW"
		if op == "DELETE" {
			record = "OLD"
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER audience_fault AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.story_id=%d AND %s.user_id=%d) EXECUTE FUNCTION audience_fault()", op, table, record, id, record, viewer))
		defer exec("DROP TRIGGER audience_fault ON " + table)
		call(1, method, path, body, 500)
		if snapshot() != before || views() != prior {
			t.Fatal("failed audience write changed committed data or another device's view")
		}
	}
	check := func(emoji string, seen bool, peerVisible bool) {
		t.Helper()
		p := read()
		count := 0
		if seen || emoji != "" {
			count++
		}
		if peerVisible {
			count++
		}
		if p.Total != count || len(p.Viewers) != count {
			t.Fatal("wrong union audience count")
		}
		for _, v := range p.Viewers {
			switch v.ID {
			case viewer:
				if v.Emoji != emoji || (v.ViewedAt != nil) != seen {
					t.Fatal("wrong viewer reaction/view state")
				}
			case peer:
				if !peerVisible || v.Emoji != "😂" || v.ViewedAt != nil {
					t.Fatal("peer's reaction-only record changed")
				}
			default:
				t.Fatal("unexpected audience member")
			}
		}
		want := `{"liked":false}`
		if emoji != "" {
			want = fmt.Sprintf(`{"liked":true,"emoji":%q}`, emoji)
		}
		for _, actor := range []int{1, 4} {
			if strings.TrimSpace(readLikes(actor)) != want {
				t.Fatal("reaction not synchronized across viewer devices")
			}
		}
	}
	check("", false, true)
	fault("story_views", "INSERT", "PUT", view, "")
	call(4, "PUT", view, "", 204)
	check("", true, true)
	before := snapshot()
	call(1, "PUT", view, "", 204)
	if snapshot() != before {
		t.Fatal("repeat view changed first-view timestamp")
	}
	fault("story_likes", "INSERT", "PUT", like, "")
	call(4, "PUT", like, "", 204)
	check("❤️", true, true)
	fault("story_likes", "UPDATE", "PUT", like, `{"emoji":"😮"}`)
	call(4, "PUT", like, `{"emoji":"😮"}`, 204)
	check("😮", true, true)
	fault("story_likes", "DELETE", "DELETE", like, "")
	call(4, "DELETE", like, "", 204)
	check("", true, true)
	before = snapshot()
	call(1, "DELETE", like, "", 204)
	if snapshot() != before {
		t.Fatal("unlike replay changed history")
	}
	// The hidden viewer never receives an audience or reaction and cannot create either.
	for _, method := range []string{"PUT", "DELETE", "GET"} {
		call(3, method, like, "", 404)
	}
	call(3, "PUT", view, "", 404)
	call(3, "GET", audience, "", 404)
	call(1, "GET", audience, "", 404)
	call(0, "PUT", view, "", 404)
	call(0, "PUT", like, "", 404)
	if snapshot() != before {
		t.Fatal("denied access changed the audience")
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", owner, peer)
	check("", true, false)
	call(2, "GET", like, "", 404)
	call(2, "PUT", view, "", 404)
	call(2, "DELETE", like, "", 404)
	if snapshot() != before {
		t.Fatal("blocking changed historical engagement rows")
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before {
		t.Fatal("migration replay changed audience")
	}
	check("", true, false)
	exec("UPDATE stories SET expires_at=NOW()-interval '1 hour' WHERE id=$1", id)
	before = snapshot()
	for _, actor := range []int{1, 4} {
		call(actor, "PUT", view, "", 404)
		call(actor, "GET", like, "", 404)
		call(actor, "PUT", like, "", 404)
	}
	call(0, "GET", audience, "", 404)
	if snapshot() != before {
		t.Fatal("expired story accepted engagement")
	}
}
