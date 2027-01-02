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
)

func TestNormalizeTopic(t *testing.T) {
	for _, tc := range []struct{ input, want string }{
		{"  # Flutter   Dev  ", "flutter dev"},
		{"FLUTTER dev", "flutter dev"},
		{"  # Công nghệ ", "công nghệ"},
		{"##", ""},
	} {
		if got := normalizeTopic(tc.input); got != tc.want {
			t.Errorf("normalizeTopic(%q)=%q want %q", tc.input, got, tc.want)
		}
	}
	if validTopic(strings.Repeat("a", 81)) || validTopic("a\x00b") {
		t.Fatal("invalid topic accepted")
	}
}

func TestNormalizeTopics(t *testing.T) {
	names, keys, ok := normalizeTopics([]string{"# Flutter", "flutter", "AI", " Công nghệ "})
	if !ok || strings.Join(names, ",") != "Flutter,AI,Công nghệ" || strings.Join(keys, ",") != "flutter,ai,công nghệ" {
		t.Fatalf("unexpected topics %v %v %v", names, keys, ok)
	}
	for _, invalid := range [][]string{{"##"}, {strings.Repeat("a", 81)}, {"1", "2", "3", "4", "5", "6"}} {
		if _, _, ok := normalizeTopics(invalid); ok {
			t.Fatalf("accepted invalid topics %v", invalid)
		}
	}
}

func TestNormalizeTopicsCanonicalKey(t *testing.T) {
	// Unicode whitespace can disappear during display-name normalization.
	// A normalized topic must still have a non-empty canonical key.
	for _, topic := range []string{"#\u00a0#", "#\u2003##"} {
		if _, _, ok := normalizeTopics([]string{topic}); ok {
			t.Fatal("accepted a topic without a canonical key")
		}
	}
	if !validTopic("") {
		t.Fatal("empty discovery filter must still be accepted")
	}
	names, keys, ok := normalizeTopics([]string{"#\u00a0# Travel", "travel"})
	if !ok || len(names) != 1 || len(keys) != 1 || names[0] != "# Travel" || keys[0] != "travel" {
		t.Fatalf("valid Unicode topic changed: %v %v %v", names, keys, ok)
	}
}

func TestTopicDiscoveryIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to run PostgreSQL topic discovery test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	// Merging and replaying migrations must not modify the shared topic catalog.
	db := newVolumeFixturePool(t, nil)
	var err error
	secret := "topic-integration-secret"
	key := fmt.Sprintf("test topic %d", time.Now().UnixNano())
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	for i := range ids {
		username := fmt.Sprintf("topic_%d_%d", time.Now().UnixNano(), i)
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
	mux.Handle("PUT /api/feed/topics/merge", authx.Middleware(secret, http.HandlerFunc(s.mergeTopic)))
	mux.Handle("GET /api/feed/topics", authx.Middleware(secret, http.HandlerFunc(s.listTopics)))
	mux.Handle("PUT /api/feed/topics/preference", authx.Middleware(secret, http.HandlerFunc(s.changeTopicPreference)))
	mux.Handle("DELETE /api/feed/topics/preference", authx.Middleware(secret, http.HandlerFunc(s.changeTopicPreference)))
	mux.Handle("GET /api/feed/topics/onboarding", authx.Middleware(secret, http.HandlerFunc(s.topicOnboarding)))
	mux.Handle("PUT /api/feed/topics/onboarding", authx.Middleware(secret, http.HandlerFunc(s.topicOnboarding)))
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
	publish := func(actor int, topic string) {
		body, _ := json.Marshal(map[string]any{"content": "topic test", "topic": topic, "visibility": "public", "publishLocation": map[string]any{"latitude": 21.0, "longitude": 105.8, "accuracy": 10, "capturedAt": time.Now().UTC()}})
		request(actor, "POST", "/api/posts", string(body), 201)
	}
	list := func(suggest bool) []topicSummary {
		path := "/api/feed/topics?q=" + url.QueryEscape(key)
		if suggest {
			path += "&suggest=1"
		}
		var topics []topicSummary
		if err := json.Unmarshal(request(2, "GET", path, "", 200), &topics); err != nil {
			t.Fatal(err)
		}
		return topics
	}
	publish(0, "# "+strings.ToUpper(key))
	publish(0, key)
	if got := list(false); len(got) != 0 {
		t.Fatalf("one author must not activate community: %+v", got)
	}
	if got := list(true); len(got) != 1 || got[0].AuthorCount != 1 || got[0].PostCount != 2 {
		t.Fatalf("suggestions: %+v", got)
	}
	request(1, "POST", "/api/posts", fmt.Sprintf(`{"content":"private","topic":%q,"visibility":"private"}`, key), 400)
	publish(1, key)
	if got := list(false); len(got) != 1 || got[0].AuthorCount != 2 || got[0].PostCount != 3 {
		t.Fatalf("community: %+v", got)
	}
	var posts []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?scope=public&topic="+url.QueryEscape(key), "", 200), &posts); err != nil {
		t.Fatal(err)
	}
	if len(posts) != 3 {
		t.Fatalf("topic filter returned %d posts", len(posts))
	}
	for _, p := range posts {
		if p.TopicKey != key || p.CommunityID != nil {
			t.Fatalf("wrong topic post: %+v", p)
		}
	}
	second := key + " second"
	body, _ := json.Marshal(map[string]any{"content": "multi topic test", "topics": []string{key, second, strings.ToUpper(key)}, "visibility": "public", "publishLocation": map[string]any{"latitude": 21.0, "longitude": 105.8, "accuracy": 10, "capturedAt": time.Now().UTC()}})
	var multi post
	if err := json.Unmarshal(request(0, "POST", "/api/posts", string(body), 201), &multi); err != nil {
		t.Fatal(err)
	}
	if len(multi.Topics) != 2 {
		t.Fatalf("expected two distinct topics: %+v", multi)
	}
	var result []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?scope=public&topic="+url.QueryEscape(second), "", 200), &result); err != nil {
		t.Fatal(err)
	}
	if len(result) != 1 || result[0].ID != multi.ID || len(result[0].Topics) != 2 {
		t.Fatalf("secondary topic missing post: %+v", result)
	}

	t.Run("topic pagination preserves counts and discovery threshold", func(t *testing.T) {
		base := "/api/feed/topics?q=" + url.QueryEscape(key)
		for _, tc := range []struct {
			query string
			keys  []string
			next  int
			more  bool
		}{
			{"&paged=1&suggest=1&limit=1", []string{key}, 1, true},
			{"&paged=1&suggest=1&limit=1&offset=1", []string{second}, 2, false},
			{"&paged=1&suggest=1&limit=1&offset=2", nil, 2, false},
			{"&paged=1&suggest=1&limit=100", []string{key, second}, 2, false},
			{"&paged=1&suggest=1&limit=100&offset=1000000", nil, 1000000, false},
			{"&paged=1&limit=1", []string{key}, 1, false},
			{"&paged=1&limit=1&offset=1", nil, 1, false},
			{"&paged=1&exact=1&limit=1", []string{key}, 1, false},
		} {
			var page struct {
				Items      []topicSummary
				NextOffset int
				HasMore    bool
			}
			if err := json.Unmarshal(request(2, "GET", base+tc.query, "", 200), &page); err != nil {
				t.Fatal(err)
			}
			if page.Items == nil || len(page.Items) != len(tc.keys) || page.NextOffset != tc.next || page.HasMore != tc.more {
				t.Fatalf("topic page %q: count=%d next=%d more=%t", tc.query, len(page.Items), page.NextOffset, page.HasMore)
			}
			for i, k := range tc.keys {
				posts, authors := 4, 2
				if k == second {
					posts, authors = 1, 1
				}
				got := page.Items[i]
				if got.Key != k || got.PostCount != posts || got.AuthorCount != authors || got.RecentCount != posts {
					t.Fatalf("topic page %q: wrong key, order or counts", tc.query)
				}
			}
		}
		for _, query := range []string{"&limit=0", "&limit=101", "&limit=abc", "&offset=-1", "&offset=1000001"} {
			request(2, "GET", base+query, "", 400)
		}
		if got := list(true); len(got) != 2 || got[0].Key != key || got[1].Key != second || got[0].PostCount != 4 || got[1].PostCount != 1 {
			t.Fatal("paged queries changed legacy suggestion result")
		}
	})

	// Following a visible Topic includes its posts even without a friend link.
	pref := "/api/feed/topics/preference?key=" + url.QueryEscape(key)
	request(2, "PUT", pref+"&preference=follow", "", 200)
	if got := list(false); len(got) != 1 || got[0].Preference != "follow" {
		t.Fatalf("follow missing: %+v", got)
	}
	var following []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?scope=following&limit=100", "", 200), &following); err != nil {
		t.Fatal(err)
	}
	found := false
	for _, item := range following {
		if item.ID == multi.ID {
			found = true
		}
	}
	if !found {
		t.Fatal("followed topic post missing from following feed")
	}
	request(2, "PUT", pref+"&preference=mute", "", 200)
	var feed []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?limit=100", "", 200), &feed); err != nil {
		t.Fatal(err)
	}
	for _, item := range feed {
		if item.ID == multi.ID {
			t.Fatal("muted topic post leaked to feed")
		}
	}
	// Muting is a preference, not access control; explicit topic navigation still works.
	if err := json.Unmarshal(request(2, "GET", "/api/posts?scope=public&topic="+url.QueryEscape(second), "", 200), &result); err != nil || len(result) != 1 {
		t.Fatalf("explicit topic lost after mute: %v %+v", err, result)
	}
	request(2, "DELETE", pref, "", 200)
	request(2, "DELETE", pref, "", 200)
	request(2, "PUT", "/api/feed/topics/preference?key=missing-topic-"+url.QueryEscape(key)+"&preference=follow", "", 404)
	request(2, "PUT", "/api/feed/topics/onboarding", `{"keys":["unknown invalid topic"]}`, 400)
	request(2, "PUT", "/api/feed/topics/onboarding", `{"keys":["du lịch"]}`, 200)
	var onboarding struct {
		Completed bool `json:"completed"`
	}
	if err := json.Unmarshal(request(2, "GET", "/api/feed/topics/onboarding", "", 200), &onboarding); err != nil || !onboarding.Completed {
		t.Fatalf("onboarding not completed: %v %+v", err, onboarding)
	}

	// Verify legacy single-topic backfill, repeated migrations and privacy.
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	count := func(want int, query string, args ...any) {
		t.Helper()
		var got int
		if err := db.QueryRow(ctx, query, args...).Scan(&got); err != nil || got != want {
			t.Fatalf("count=%d want=%d err=%v query=%s", got, want, err, query)
		}
	}
	legacy := key + " legacy"
	exec("INSERT INTO posts(user_id,content,visibility,topic_key,topic_name) VALUES($1,'old','public',$2,$2),($1,'secret','private',$2,$2)", ids[0], legacy)
	for i := 0; i < 2; i++ {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	count(1, "SELECT count(*) FROM post_topics WHERE topic_key=$1", legacy)
	count(26, "SELECT count(*) FROM topics WHERE curated")
	count(12, "SELECT count(*) FROM topic_categories")

	t.Run("exact topic visibility and alias", func(t *testing.T) {
		exactKey, exactAlias := key+" exact_%", key+" alternate"
		exec("INSERT INTO topics(key,name,category_key) VALUES($1,'Exact topic','travel')", exactKey)
		exec("INSERT INTO topic_aliases(alias_key,topic_key) VALUES($1,$2)", exactAlias, exactKey)
		defer db.Exec(context.Background(), "DELETE FROM topic_aliases WHERE alias_key=$1", exactAlias)
		exec(`INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names,created_at)
		 VALUES($1,'first','public',ARRAY[$3],ARRAY['First spelling'],now()-interval '8 days'),
		 ($1,'second','public',ARRAY[$3],ARRAY['Second spelling'],now()),
		 ($2,'third','public',ARRAY[$3],ARRAY['Third spelling'],now())`, ids[0], ids[1], exactKey)
		exec(`INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names,archived_at,moderation_removed_at)
		 VALUES($1,'archived','public',ARRAY[$2],ARRAY['Archived'],now(),NULL),
		 ($1,'removed','public',ARRAY[$2],ARRAY['Removed'],NULL,now()),
		 ($1,'private','private',ARRAY[$2],ARRAY['Private'],NULL,NULL),
		 ($1,'friends','friends',ARRAY[$2],ARRAY['Friends'],NULL,NULL)`, ids[1], exactKey)
		var original int64
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'hidden original','private') RETURNING id", ids[1]).Scan(&original); err != nil {
			t.Fatal(err)
		}
		exec(`INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names,repost_of,repost_kind)
		 VALUES($1,'quote','public',ARRAY[$2],ARRAY['Quote'],$3,'quote')`, ids[0], exactKey, original)
		read := func(q, extra string) []topicSummary {
			t.Helper()
			var got []topicSummary
			if err := json.Unmarshal(request(2, "GET", "/api/feed/topics?exact=1&q="+url.QueryEscape(q)+extra, "", 200), &got); err != nil {
				t.Fatal(err)
			}
			return got
		}
		for _, q := range []string{exactKey, exactAlias} {
			got := read(q, "&category=travel")
			if len(got) != 1 || got[0].Key != exactKey || got[0].Name != "First spelling" || got[0].PostCount != 3 || got[0].AuthorCount != 2 || got[0].RecentCount != 2 {
				t.Fatalf("exact %q: %+v", q, got)
			}
		}
		if got := read(exactAlias, "&category=food"); len(got) != 0 {
			t.Fatalf("wrong category: %+v", got)
		}
		if got := read(exactKey+" missing", ""); len(got) != 0 {
			t.Fatalf("unknown key: %+v", got)
		}
		for _, pair := range [][2]int64{{ids[0], ids[2]}, {ids[2], ids[0]}} {
			exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
			got := read(exactAlias, "")
			exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
			if len(got) != 1 || got[0].Name != "Third spelling" || got[0].PostCount != 1 || got[0].AuthorCount != 1 || got[0].RecentCount != 1 {
				t.Fatalf("block direction: %+v", got)
			}
		}
		empty := key + " empty"
		exec("INSERT INTO topics(key,name,category_key,curated) VALUES($1,'Curated empty','travel',true)", empty)
		defer db.Exec(context.Background(), "DELETE FROM topics WHERE key=$1", empty)
		if got := read(empty, ""); len(got) != 1 || got[0].Name != "Curated empty" || got[0].PostCount != 0 || got[0].AuthorCount != 0 {
			t.Fatalf("curated empty: %+v", got)
		}
	})

	t.Run("topic suggestions respect original post access", func(t *testing.T) {
		topic := fmt.Sprintf("repost scope %d", time.Now().UnixNano())
		var posts []int64
		defer func() {
			db.Exec(context.Background(), "DELETE FROM posts WHERE id=ANY($1)", posts)
			db.Exec(context.Background(), "DELETE FROM topics WHERE key=$1", topic)
		}()
		insert := func(query string, args ...any) int64 {
			t.Helper()
			var id int64
			if err := db.QueryRow(ctx, query, args...).Scan(&id); err != nil {
				t.Fatal(err)
			}
			posts = append(posts, id)
			return id
		}
		insert("INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names) VALUES($1,'base','public',ARRAY[$2],ARRAY['Base']) RETURNING id", ids[2], topic)
		original := insert("INSERT INTO posts(user_id,content,visibility) VALUES($1,'original','public') RETURNING id", ids[1])
		insert("INSERT INTO posts(user_id,content,visibility,topic_keys,topic_names,repost_of,repost_kind) VALUES($1,'quote','public',ARRAY[$2],ARRAY['Quote'],$3,'quote') RETURNING id", ids[0], topic, original)
		check := func(visible bool) {
			t.Helper()
			for _, suggest := range []bool{false, true} {
				path := "/api/feed/topics?q=" + url.QueryEscape(topic)
				if suggest {
					path += "&suggest=1"
				}
				var got []topicSummary
				if err := json.Unmarshal(request(2, "GET", path, "", 200), &got); err != nil {
					t.Fatal(err)
				}
				if !visible && !suggest {
					if len(got) != 0 {
						t.Fatalf("hidden repost activated topic: %+v", got)
					}
					continue
				}
				want := 1
				if visible {
					want = 2
				}
				if len(got) != 1 || got[0].Key != topic || got[0].Name != "Base" || got[0].PostCount != want || got[0].AuthorCount != want {
					t.Fatalf("topic counts want %d: %+v", want, got)
				}
			}
		}
		check(true)
		exec("UPDATE posts SET visibility='friends' WHERE id=$1", original)
		check(false)
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'pending')", ids[1], ids[2])
		defer db.Exec(context.Background(), "DELETE FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", ids[1], ids[2])
		check(false)
		exec("UPDATE friend_connections SET status='accepted' WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", ids[1], ids[2])
		check(true)
		for _, pair := range [][2]int64{{ids[1], ids[2]}, {ids[2], ids[1]}} {
			exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
			check(false)
			exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		}
		exec("UPDATE posts SET visibility='public',archived_at=now() WHERE id=$1", original)
		check(false)
		exec("UPDATE posts SET archived_at=NULL,moderation_removed_at=now() WHERE id=$1", original)
		check(false)
		exec("UPDATE posts SET moderation_removed_at=NULL,visibility='private',user_id=$2 WHERE id=$1", original, ids[2])
		check(false)
		exec("UPDATE posts SET visibility='friends' WHERE id=$1", original)
		check(true)
	})
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2])
	if got := list(false); len(got) != 0 {
		t.Fatalf("blocked author counted: %+v", got)
	}
	request(2, "PUT", "/api/feed/topics/preference?key="+url.QueryEscape(second)+"&preference=follow", "", 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1", ids[0])
	request(2, "PUT", pref+"&preference=mute", "", 200)
	request(2, "PUT", "/api/feed/topics/preference?key="+url.QueryEscape("du lịch")+"&preference=follow", "", 200)
	merge := fmt.Sprintf(`{"source":%q,"target":"du lịch"}`, key)
	request(2, "PUT", "/api/feed/topics/merge", merge, 403)
	exec("INSERT INTO feed_moderators(user_id) VALUES($1)", ids[2])
	// A merge affects posts, preferences, aliases and travel community entries
	// under one transaction. Keep one actual question and its answer in the graph.
	var entry int64
	if err := db.QueryRow(ctx, `INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,published)
 VALUES($1,'00000000-0000-4000-8000-000000000218','question','Hỏi đường','Đi đâu?','vn-01',$2,TRUE)
 RETURNING id`, ids[0], key).Scan(&entry); err != nil {
		t.Fatal(err)
	}
	exec(`INSERT INTO travel_hub_answers(entry_id,user_id,client_id,body,helpful) VALUES($1,$2,'00000000-0000-4000-8000-000000000219','Đi bộ',TRUE)`, entry, ids[1])
	snapshot := func() string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
   'posts',(SELECT jsonb_agg(to_jsonb(p) ORDER BY id) FROM posts p),
   'postTopics',(SELECT jsonb_agg(to_jsonb(p) ORDER BY post_id,topic_key) FROM post_topics p),
   'preferences',(SELECT jsonb_agg(to_jsonb(p) ORDER BY user_id,topic_key) FROM topic_preferences p),
   'topics',(SELECT jsonb_agg(to_jsonb(t) ORDER BY key) FROM topics t),
   'aliases',(SELECT jsonb_agg(to_jsonb(a) ORDER BY alias_key) FROM topic_aliases a),
   'audit',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM topic_merge_audit a),
   'entries',(SELECT jsonb_agg(to_jsonb(h) ORDER BY id) FROM travel_hub_entries h),
   'answers',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM travel_hub_answers a))::text`).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	hubContent := func() string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object('entry',to_jsonb(h)-'topic_key','answers',(SELECT jsonb_agg(to_jsonb(a) ORDER BY id) FROM travel_hub_answers a WHERE entry_id=h.id))::text FROM travel_hub_entries h WHERE h.id=$1`, entry).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	before, beforeHub := snapshot(), hubContent()
	func() {
		exec(`CREATE FUNCTION fixture_topic_audit_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture merge audit commit failure'; END $$`)
		defer exec("DROP FUNCTION fixture_topic_audit_fault()")
		exec(`CREATE CONSTRAINT TRIGGER fixture_topic_audit_fault AFTER INSERT ON topic_merge_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_topic_audit_fault()`)
		defer exec("DROP TRIGGER fixture_topic_audit_fault ON topic_merge_audit")
		request(2, "PUT", "/api/feed/topics/merge", merge, 503)
		if snapshot() != before {
			t.Fatal("failed merge changed topic graph")
		}
	}()
	request(2, "PUT", "/api/feed/topics/merge", merge, 200)
	count(1, "SELECT count(*) FROM travel_hub_entries WHERE id=$1 AND topic_key='du lịch'", entry)
	if hubContent() != beforeHub {
		t.Fatal("merge changed travel question or answer content")
	}
	after := snapshot()
	request(2, "PUT", "/api/feed/topics/merge", merge, 200)
	if snapshot() != after {
		t.Fatal("merge replay changed topic graph")
	}
	count(1, "SELECT count(*) FROM topic_merge_audit WHERE source_key=$1", key)
	count(0, "SELECT count(*) FROM post_topics WHERE topic_key=$1", key)
	count(1, "SELECT count(*) FROM topic_preferences WHERE user_id=$1 AND topic_key='du lịch' AND preference='mute'", ids[2])
	request(2, "PUT", "/api/feed/topics/onboarding", `{"keys":["du lịch"]}`, 200)
	count(1, "SELECT count(*) FROM topic_preferences WHERE user_id=$1 AND topic_key='du lịch' AND preference='mute'", ids[2])
	publish(0, key)
	var alias []topicSummary
	if err := json.Unmarshal(request(2, "GET", "/api/feed/topics?exact=1&q="+url.QueryEscape(key), "", 200), &alias); err != nil || len(alias) != 1 || alias[0].Key != "du lịch" {
		t.Fatalf("alias: %v %+v", err, alias)
	}
	count(4, "SELECT count(*) FROM posts WHERE user_id=$1 AND topic_key='du lịch'", ids[0])
	request(2, "DELETE", pref, "", 200)
	request(1, "PUT", "/api/feed/topics/onboarding", `{"keys":[]}`, 200)
	count(0, "SELECT count(*) FROM topic_preferences WHERE user_id=$1", ids[1])
	var page []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?limit=2", "", 200), &page); err != nil || len(page) != 2 || page[0].RecommendationOrder == 0 {
		t.Fatalf("ranking: %v %+v", err, page)
	}
	boundary := page[1].ID
	publish(0, key)
	if err := json.Unmarshal(request(2, "GET", fmt.Sprintf("/api/posts?limit=2&before=%d", boundary), "", 200), &page); err != nil || len(page) != 2 {
		t.Fatal("missing next page")
	}
	for _, item := range page {
		if item.ID >= boundary || item.RecommendationOrder >= boundary {
			t.Fatal("overlapping ranked pages")
		}
	}

	// A fresh friend outside the newest chronological page must still be first.
	exec("UPDATE posts SET created_at=now()-INTERVAL '2 days' WHERE user_id=ANY($1)", ids)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted') ON CONFLICT(user_low,user_high) DO UPDATE SET status='accepted'", ids[0], ids[2])
	var friendPost int64
	if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,created_at) VALUES($1,'recent friend','public',now()-INTERVAL '1 minute') RETURNING id", ids[0]).Scan(&friendPost); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO posts(user_id,content,visibility,created_at) SELECT $1,'new stranger','public',now()-INTERVAL '1 second' FROM generate_series(1,16)", ids[1])
	var ranked rankedFeedPage
	if err := json.Unmarshal(request(2, "GET", "/api/posts?ranked=1&limit=15", "", 200), &ranked); err != nil || len(ranked.Posts) != 15 || ranked.Posts[0].ID != friendPost || ranked.NextCursor == "" {
		t.Fatalf("friend must be ranked before limit: %v %+v", err, ranked)
	}
	seen := map[int64]bool{}
	for _, p := range ranked.Posts {
		seen[p.ID] = true
	}
	var more rankedFeedPage
	if err := json.Unmarshal(request(2, "GET", "/api/posts?ranked=1&limit=15&cursor="+url.QueryEscape(ranked.NextCursor), "", 200), &more); err != nil || len(more.Posts) == 0 {
		t.Fatalf("ranked page two: %v %+v", err, more)
	}
	for _, p := range more.Posts {
		if seen[p.ID] {
			t.Fatalf("ranked cursor repeated post %d", p.ID)
		}
	}
	request(2, "GET", "/api/posts?ranked=1&cursor=invalid", "", 400)

	// Completing onboarding must be atomic and preserve existing choices.
	const interests = "/api/feed/topics/onboarding"
	exec("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'du lịch','mute'),($1,'phượt','follow')", ids[0])
	interestSnapshot := func(userIDs []int64) string {
		t.Helper()
		var raw string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
			'preferences',(SELECT jsonb_agg(to_jsonb(p) ORDER BY user_id,topic_key) FROM topic_preferences p WHERE user_id=ANY($1)),
			'onboarding',(SELECT jsonb_agg(to_jsonb(o) ORDER BY user_id) FROM topic_onboarding o WHERE user_id=ANY($1)))::text`, userIDs).Scan(&raw); e != nil {
			t.Fatal(e)
		}
		return raw
	}
	choices := func(actor int, completed bool) map[string]string {
		t.Helper()
		var v struct {
			Completed bool
			Choices   []struct{ Key, Name, Category, Preference string }
		}
		if e := json.Unmarshal(request(actor, "GET", interests, "", 200), &v); e != nil || v.Completed != completed || v.Choices == nil || completed && len(v.Choices) != 0 {
			t.Fatal("unexpected onboarding state", e)
		}
		result := map[string]string{}
		for _, c := range v.Choices {
			if _, duplicate := result[c.Key]; duplicate || c.Key == "" || c.Name == "" || c.Category == "" || c.Preference == "mute" {
				t.Fatal("invalid or muted onboarding choice")
			}
			result[c.Key] = c.Preference
		}
		return result
	}
	initial := choices(0, false)
	if _, shown := initial["du lịch"]; shown || initial["phượt"] != "follow" {
		t.Fatal("existing interests not respected")
	}
	if _, shown := initial["trekking"]; !shown {
		t.Fatal("curated interest missing")
	}
	choices(1, true)
	choices(2, true)
	baseline := interestSnapshot(ids)
	otherBefore := interestSnapshot(ids[1:])
	for _, body := range []string{
		`{"keys":["trekking","unknown invalid topic"]}`,
		`{"keys":["trekking","##"]}`,
		`{"keys":null}`,
		`{"keys":["trekking"],"unknown":true}`,
		`{"keys":["trekking"]} {}`,
		`{"keys":["1","2","3","4","5","6","7","8","9","10","11","12","13"]}`,
	} {
		request(0, "PUT", interests, body, 400)
		if interestSnapshot(ids) != baseline {
			t.Fatal("rejected interests committed partial changes")
		}
	}
	const selection = `{"keys":["TREKKING","# phượt","du lịch","trekking"]}`
	func() {
		exec(`CREATE FUNCTION fixture_onboarding_fault() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture onboarding commit failure'; END $$`)
		defer exec("DROP FUNCTION fixture_onboarding_fault()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER fixture_onboarding_fault AFTER INSERT ON topic_onboarding DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION fixture_onboarding_fault()", ids[0]))
		defer exec("DROP TRIGGER fixture_onboarding_fault ON topic_onboarding")
		request(0, "PUT", interests, selection, 500)
		if interestSnapshot(ids) != baseline {
			t.Fatal("failed onboarding commit changed prior interests")
		}
	}()
	choices(0, false)
	request(0, "PUT", interests, selection, 200)
	choices(0, true)
	count(3, "SELECT count(*) FROM topic_preferences WHERE user_id=$1", ids[0])
	count(1, "SELECT count(*) FROM topic_preferences WHERE user_id=$1 AND topic_key='du lịch' AND preference='mute'", ids[0])
	count(2, "SELECT count(*) FROM topic_preferences WHERE user_id=$1 AND topic_key IN ('phượt','trekking') AND preference='follow'", ids[0])
	if interestSnapshot(ids[1:]) != otherBefore {
		t.Fatal("onboarding changed another account's choices")
	}
	committed := interestSnapshot(ids)
	request(0, "PUT", interests, selection, 200)
	if interestSnapshot(ids) != committed {
		t.Fatal("retry changed completed onboarding")
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if interestSnapshot(ids) != committed {
		t.Fatal("migration replay changed onboarding choices")
	}
}

func TestRankedFeedDiversity(t *testing.T) {
	high, medium, low := 50, 40, 10
	posts := []post{{ID: 5, Author: "a", RecommendationScore: &medium}, {ID: 4, Author: "a", RecommendationScore: &high}, {ID: 3, Author: "b", RecommendationScore: &low}}
	assignRecommendationOrder(posts)
	if posts[0].ID != 5 || posts[1].RecommendationOrder != 5 || posts[2].RecommendationOrder != 4 || posts[0].RecommendationOrder != 3 {
		t.Fatal("unstable or repetitive page", posts)
	}
}
