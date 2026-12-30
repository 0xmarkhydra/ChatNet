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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestConversationSearchRejectsLongQuery(t *testing.T) {
	w := httptest.NewRecorder()
	(&server{}).listConversations(w, httptest.NewRequest("GET",
		"/api/conversations?limit=5&q="+url.QueryEscape(strings.Repeat("ệ", 121)), nil))
	if w.Code != http.StatusBadRequest {
		t.Fatalf("search limit: got %d, want 400", w.Code)
	}
}

func TestConversationSearchRejectsInvalidFilters(t *testing.T) {
	for _, query := range []string{"unread=not-a-boolean", "type=channel"} {
		w := httptest.NewRecorder()
		(&server{}).listConversations(w, httptest.NewRequest("GET",
			"/api/conversations?limit=5&"+query, nil))
		if w.Code != http.StatusBadRequest {
			t.Errorf("%s: got %d, want 400", query, w.Code)
		}
	}
}

// Uses an isolated/disposable database provided by the test runner.
func TestConversationSearchGlobalIntegration(t *testing.T) {
	uri, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if uri == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(uri)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("requires disposable test_* database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	prefix := fmt.Sprintf("convo_search_%d", time.Now().UnixNano())
	users := make([]int64, 2)
	for i := range users {
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'test',$3) RETURNING id`, fmt.Sprintf("%s_%d@example.invalid", prefix, i),
			fmt.Sprintf("%s_%d", prefix, i), fmt.Sprintf("Display %s %d Nguyễn Văn", prefix, i)).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		id := users[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	}
	conversations := []int64{}
	create := func(typ, name string, includeOther bool) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by)
			VALUES($1,$2,$3) RETURNING id`, typ, name, users[0]).Scan(&id); err != nil {
			t.Fatal(err)
		}
		conversations = append(conversations, id)
		if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)`, id, users[0]); err != nil {
			t.Fatal(err)
		}
		if includeOther {
			if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)`, id, users[1]); err != nil {
				t.Fatal(err)
			}
		}
		return id
	}
	defer func() {
		for _, id := range conversations {
			db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", id)
		}
	}()
	old := create("direct", "", true)
	if _, err := db.Exec(ctx, `INSERT INTO messages(conversation_id,user_id,text)
		VALUES($1,$2,$3),($1,$2,'recent unrelated')`, old, users[1], "Tìm kiếm nội dung "+prefix+" historic_"+prefix); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 28; i++ {
		create("group", fmt.Sprintf("unrelated_%02d", i), false)
	}
	named := create("group", "Kế hoạch "+prefix+" topic_"+prefix, false)
	hidden := create("group", "topic_"+prefix, false)
	if _, err := db.Exec(ctx, "DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", hidden, users[0]); err != nil {
		t.Fatal(err)
	}
	token, err := authx.Sign("test", users[0], prefix+"_0", prefix+"_0")
	if err != nil {
		t.Fatal(err)
	}
	list := func(q string, offset int, filters ...string) []conversation {
		t.Helper()
		path := fmt.Sprintf("/api/conversations?limit=5&q=%s&offset=%d", url.QueryEscape(q), offset)
		for _, filter := range filters {
			path += "&" + filter
		}
		req := httptest.NewRequest("GET", path, nil)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware("test", http.HandlerFunc(s.listConversations)).ServeHTTP(w, req)
		if w.Code != 200 {
			t.Fatalf("%s: %d %s", path, w.Code, w.Body.String())
		}
		var result []conversation
		if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil {
			t.Fatal(err)
		}
		return result
	}
	if result := list("historic_"+prefix, 0); len(result) != 1 || result[0].ID != old {
		t.Fatalf("historical message not searchable: %+v", result)
	}
	if result := list(prefix+"_1", 0); len(result) != 1 || result[0].ID != old {
		t.Fatalf("username not searchable: %+v", result)
	}
	if result := list("Display "+prefix+" 1", 0); len(result) != 1 || result[0].ID != old {
		t.Fatalf("display name not searchable: %+v", result)
	}
	if result := list("tim kiem noi dung "+prefix, 0); len(result) != 1 || result[0].ID != old {
		t.Fatalf("accent-insensitive historical message search failed: %+v", result)
	}
	if result := list("nguyen van", 0); len(result) != 1 || result[0].ID != old {
		t.Fatalf("accent-insensitive participant name search failed: %+v", result)
	}
	if result := list("ke hoach "+prefix, 0); len(result) != 1 || result[0].ID != named {
		t.Fatalf("accent-insensitive group search failed: %+v", result)
	}
	if result := list("topic_"+prefix, 0); len(result) != 1 || result[0].ID != named {
		t.Fatalf("non-member conversation leaked: %+v", result)
	}
	first := list("unrelated_", 0)
	second := list("unrelated_", 5)
	if len(first) != 5 || len(second) != 5 || first[4].ID == second[0].ID {
		t.Fatalf("pagination repeated or truncated: first=%+v second=%+v", first, second)
	}
	if result := list("historic_"+prefix, 0, "unread=true"); len(result) != 1 || result[0].ID != old {
		t.Fatalf("unread search should include matching unread conversation: %+v", result)
	}
	if result := list("unrelated_", 0, "unread=true"); len(result) != 0 {
		t.Fatalf("unread filter should be applied before pagination: %+v", result)
	}
	if result := list("historic_"+prefix, 0, "type=group"); len(result) != 0 {
		t.Fatalf("group filter returned direct conversation: %+v", result)
	}
	if result := list("unrelated_", 0, "type=group"); len(result) != 5 {
		t.Fatalf("group search pagination failed: %+v", result)
	}
}

func TestConversationLiteralSearchPrivacyIntegration(t *testing.T) {
	f := newReceiptHistoryFixture(t, 8, 12, true)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := f.db.Exec(f.ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e := rdb.Ping(f.ctx).Err(); e != nil {
		t.Fatal(e)
	}
	srv := &server{db: f.db, redis: rdb}
	h := authx.Middleware("receipt-fixture", http.HandlerFunc(srv.listConversations))
	list := func(q string, filters ...string) []conversation {
		t.Helper()
		path := "/api/conversations?limit=30&q=" + url.QueryEscape(q)
		for _, filter := range filters {
			path += "&" + filter
		}
		r := httptest.NewRequest("GET", path, nil)
		r.Header.Set("Authorization", "Bearer "+f.token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != 200 {
			t.Fatalf("status %d: %s", w.Code, w.Body.String())
		}
		var rows []conversation
		if e := json.Unmarshal(w.Body.Bytes(), &rows); e != nil {
			t.Fatal(e)
		}
		return rows
	}
	check := func(q string, want int64, filters ...string) {
		t.Helper()
		got := list(q, filters...)
		if want == 0 {
			if len(got) != 0 {
				t.Fatalf("hidden query returned %d rows", len(got))
			}
			return
		}
		if len(got) != 1 || got[0].ID != want {
			t.Fatalf("query %q returned %v want %d", q, got, want)
		}
	}
	// Fixture contains literal metacharacters, accents and a deceptive nonmatching message.
	exec(`UPDATE messages SET text=$2 WHERE id=$1`, f.messages[5], `Nguyễn searchable [x]%_\ 🙂`)
	exec(`UPDATE messages SET text='Nguyễn searchable xxx 🙂' WHERE id=$1`, f.messages[6])
	exec(`UPDATE messages SET text='cleared-search-secret' WHERE id=$1`, f.messages[0])
	exec(`UPDATE conversation_members SET cleared_through_message_id=$3 WHERE conversation_id=$1 AND user_id=$2`, f.room, f.viewer, f.messages[0])
	exec(`UPDATE messages SET text='deleted-search-secret',deleted_at=now() WHERE id=$1`, f.messages[1])
	exec(`UPDATE messages SET text='expired-search-secret',expires_at=now()-interval '1 day' WHERE id=$1`, f.messages[2])
	exec(`UPDATE messages SET text='blocked-search-secret',user_id=$2 WHERE id=$1`, f.messages[3], f.ids[2])
	exec(`UPDATE messages SET text='blocked-search-secret',user_id=$2 WHERE id=$1`, f.messages[4], f.ids[3])
	var hiddenChannel int64
	if e := f.db.QueryRow(f.ctx, `INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'hidden fixture',$2,true) RETURNING id`, f.room, f.ids[0]).Scan(&hiddenChannel); e != nil {
		t.Fatal(e)
	}
	exec(`INSERT INTO messages(conversation_id,channel_id,user_id,text) VALUES($1,$2,$3,'private-search-secret')`, f.room, hiddenChannel, f.ids[0])
	check(`NGUYEN SEARCHABLE [x]%_\ 🙂`, f.room)
	check(`[x]%_\`, f.room)
	for _, q := range []string{"cleared-search-secret", "deleted-search-secret", "expired-search-secret", "blocked-search-secret", "private-search-secret"} {
		check(q, 0)
	}
	exec(`INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname) VALUES($1,$2,'Nickname Nguyễn [%_]')`, f.viewer, f.ids[4])
	check("nickname nguyen [%_]", f.room)
	// Search still includes archived rooms by default, but not locked rooms without unlock.
	exec(`INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2)`, f.room, f.viewer)
	check("searchable", f.room, "archived=true")
	check("searchable", 0, "archived=false")
	exec("UPDATE conversation_members SET locked_at=now() WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer)
	check("searchable", 0)
	exec("UPDATE conversation_members SET locked_at=NULL WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer)
	check("searchable", f.room)
	exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", f.channel, f.viewer)
	check("searchable", 0)
	// Direct history after a block retains existing search policy.
	var direct int64
	if e := f.db.QueryRow(f.ctx, `INSERT INTO conversations(type,created_by) VALUES('direct',$1) RETURNING id`, f.viewer).Scan(&direct); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := f.db.Exec(f.ctx, "DELETE FROM conversations WHERE id=$1", direct); e != nil {
			t.Error(e)
		}
	})
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", direct, f.viewer, f.ids[2])
	exec(`INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'direct blocked literal')`, direct, f.ids[2])
	check("direct blocked literal", direct)
	// A hidden saved room may not leak via accidental membership.
	var saved int64
	if e := f.db.QueryRow(f.ctx, `INSERT INTO conversations(type,created_by,saved_owner_id,name) VALUES('direct',$1,$1,'saved isolated secret') RETURNING id`, f.ids[0]).Scan(&saved); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := f.db.Exec(f.ctx, "DELETE FROM conversations WHERE id=$1", saved); e != nil {
			t.Error(e)
		}
	})
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", saved, f.viewer, f.ids[0])
	check("saved isolated secret", 0)
	// Query length caps use rune count.
	exec("UPDATE conversations SET name=$2 WHERE id=$1", direct, strings.Repeat("à", 120))
	check(strings.Repeat("a", 120), direct)
	exec("UPDATE conversation_members SET history_hidden=true,cleared_through_message_id=(SELECT max(id) FROM messages WHERE conversation_id=$1) WHERE conversation_id=$1 AND user_id=$2", direct, f.viewer)
	check(strings.Repeat("a", 120), 0)
}

func TestConversationStatsOrderAndUnreadIntegration(t *testing.T) {
	f := newReceiptHistoryFixture(t, 8, 12, true)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := f.db.Exec(f.ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e := rdb.Ping(f.ctx).Err(); e != nil {
		t.Fatal(e)
	}
	srv := &server{db: f.db, redis: rdb}
	h := authx.Middleware("receipt-fixture", http.HandlerFunc(srv.listConversations))
	ids := f.messages
	exec("UPDATE conversations SET name='stats fixture group',created_at='2026-01-01T00:00:00Z' WHERE id=$1", f.room)
	exec("UPDATE messages SET user_id=$2,text='stats fixture latest',created_at='2026-01-02T00:00:00Z' WHERE conversation_id=$1", f.room, f.ids[0])
	exec("UPDATE conversation_members SET last_read_message_id=$3,cleared_through_message_id=$4 WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer, ids[11], ids[1])
	exec("INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id) VALUES($1,$2,$3,$4)", f.room, f.viewer, f.channel, ids[4])
	exec("UPDATE messages SET created_at='2026-01-04T00:00:00Z',deleted_at=now() WHERE id=$1", ids[5])
	exec("UPDATE messages SET created_at='2026-01-06T00:00:00Z',expires_at=now()-interval '1 day' WHERE id=$1", ids[6])
	exec("UPDATE messages SET user_id=$2 WHERE id=$1", ids[7], f.viewer)
	exec("UPDATE messages SET created_at='2026-01-05T00:00:00Z',user_id=$2 WHERE id=$1", ids[8], f.ids[2])
	exec("UPDATE messages SET created_at='2026-01-05T00:00:00Z',user_id=$2 WHERE id=$1", ids[9], f.ids[3])
	var hiddenChannel int64
	if e := f.db.QueryRow(f.ctx, `INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'hidden stats channel',$2,true) RETURNING id`, f.room, f.ids[0]).Scan(&hiddenChannel); e != nil {
		t.Fatal(e)
	}
	exec(`INSERT INTO messages(conversation_id,channel_id,user_id,text,created_at) VALUES($1,$2,$3,'hidden latest','2026-01-07T00:00:00Z')`, f.room, hiddenChannel, f.ids[0])
	create := func(typ, name string, peer int64) int64 {
		t.Helper()
		var id int64
		if e := f.db.QueryRow(f.ctx, `INSERT INTO conversations(type,name,created_by,created_at) VALUES($1,$2,$3,'2026-01-01T00:00:00Z') RETURNING id`, typ, name, f.viewer).Scan(&id); e != nil {
			t.Fatal(e)
		}
		t.Cleanup(func() {
			if _, e := f.db.Exec(f.ctx, "DELETE FROM conversations WHERE id=$1", id); e != nil {
				t.Error(e)
			}
		})
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", id, f.viewer, peer)
		return id
	}
	other := create("group", "stats fixture comparator", f.ids[0])
	exec(`INSERT INTO messages(conversation_id,user_id,text,created_at) VALUES($1,$2,'stats fixture comparator','2026-01-03T00:00:00Z')`, other, f.ids[0])
	blockedDirect := create("direct", "stats fixture direct", f.ids[2])
	exec(`INSERT INTO messages(conversation_id,user_id,text,created_at) VALUES($1,$2,'stats fixture blocked direct','2026-01-05T00:00:00Z')`, blockedDirect, f.ids[2])
	exec(`INSERT INTO messages(conversation_id,user_id,text,created_at) VALUES($1,$2,'stats fixture own direct','2026-01-02T00:00:00Z')`, blockedDirect, f.viewer)
	list := func(query string) []conversation {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/conversations?limit=30"+query, nil)
		r.Header.Set("Authorization", "Bearer "+f.token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != 200 {
			t.Fatalf("status=%d %s", w.Code, w.Body.String())
		}
		var got []conversation
		if e := json.Unmarshal(w.Body.Bytes(), &got); e != nil {
			t.Fatal(e)
		}
		return got
	}
	check := func(query string, wants ...int64) []conversation {
		t.Helper()
		got := list(query)
		if len(got) != len(wants) {
			t.Fatalf("got %d want %d %s", len(got), len(wants), query)
		}
		for i, id := range wants {
			if got[i].ID != id {
				t.Fatalf("position %d id %d want %d", i, got[i].ID, id)
			}
		}
		return got
	}
	for _, q := range []string{"", "&q=stats%20fixture"} {
		got := check(q, blockedDirect, f.room, other)
		if got[0].UnreadCount != 0 || got[1].UnreadCount != 3 || got[2].UnreadCount != 1 {
			t.Fatalf("unread counts %d/%d/%d", got[0].UnreadCount, got[1].UnreadCount, got[2].UnreadCount)
		}
		// Last-message projection is by ID, not by maximum timestamp used in ordering.
		if got[1].LastMessage != "stats fixture latest" || got[1].LastMessageAt == nil || !got[1].LastMessageAt.Equal(time.Date(2026, 1, 2, 0, 0, 0, 0, time.UTC)) {
			t.Fatal("latest view", got[1])
		}
		check(q+"&unread=true", f.room, other)
	}
	exec("UPDATE conversation_members SET pinned_at=now() WHERE conversation_id=$1 AND user_id=$2", other, f.viewer)
	check("", other, blockedDirect, f.room)
	exec("UPDATE conversation_members SET manual_unread=true WHERE conversation_id=$1 AND user_id=$2", blockedDirect, f.viewer)
	check("&unread=true", other, blockedDirect, f.room)
	var category int64
	if e := f.db.QueryRow(f.ctx, "INSERT INTO conversation_categories(user_id,name,color) VALUES($1,'stats category','indigo') RETURNING id", f.viewer).Scan(&category); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO conversation_category_assignments(user_id,conversation_id,category_id) VALUES($1,$2,$3)", f.viewer, f.room, category)
	check(fmt.Sprintf("&category=%d", category), f.room)
	exec("INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2)", other, f.viewer)
	check("", blockedDirect, f.room)
	check("&archived=true", other)
	exec("UPDATE conversation_members SET locked_at=now() WHERE conversation_id=$1 AND user_id=$2", blockedDirect, f.viewer)
	check("", f.room)
	exec("UPDATE group_channel_reads SET last_read_message_id=$4 WHERE conversation_id=$1 AND user_id=$2 AND channel_id=$3", f.room, f.viewer, f.channel, ids[11])
	check("&unread=true")
	check(fmt.Sprintf("&id=%d", f.room), f.room)
	exec("UPDATE conversation_members SET history_hidden=true,cleared_through_message_id=(SELECT max(id) FROM messages WHERE conversation_id=$1) WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer)
	check("")
}
