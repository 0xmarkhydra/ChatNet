package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestUserSuggestionTiersIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable test database required")
	}
	trace := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = trace
	ctx := context.Background()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	redisTrace := &conversationRedisTrace{}
	rdb.AddHook(redisTrace)
	t.Cleanup(func() { _ = rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	prefix := fmt.Sprintf("udv_%d_", time.Now().UnixNano())
	var ids []int64
	var keys []string
	var conversations []int64
	t.Cleanup(func() {
		if len(keys) > 0 {
			if err := rdb.Del(ctx, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
		if _, err := db.Exec(ctx, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", conversations); err != nil {
			t.Error(err)
		}
		for part := range slices.Chunk(ids, 250) {
			if _, err := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", part); err != nil {
				t.Error(err)
			}
		}
	})
	// Distinct timestamps make the specified ordering deterministic.
	rs, err := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name,created_at,show_online_status)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i,CASE WHEN i<=27 THEN '2099-01-01'::timestamptz+i*interval '1 second' ELSE '2000-01-01'::timestamptz END,
 i%5<>0 FROM generate_series(1,2027)i RETURNING id`, prefix)
	if err != nil {
		t.Fatal(err)
	}
	for rs.Next() {
		var id int64
		if err = rs.Scan(&id); err != nil {
			rs.Close()
			t.Fatal(err)
		}
		ids = append(ids, id)
	}
	rs.Close()
	if err = rs.Err(); err != nil || len(ids) != 2027 {
		t.Fatalf("fixture users %d: %v", len(ids), err)
	}
	slices.Sort(ids)
	viewer := ids[12]
	for _, i := range []int{1, 25} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($2,$1)", viewer, ids[i])
	}
	for _, i := range []int{2, 24} {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", viewer, ids[i])
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'pending')", viewer, ids[26])
	exec("UPDATE users SET searchable_by_username=false,searchable_by_name=false WHERE id=$1", ids[4])
	// A true mutual friend and one blocked mutual friend.
	for _, i := range []int{2, 24} {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[6], ids[i])
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[6], ids[24])
	conversation := func(typ string, members []int64) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,$2,$3) RETURNING id", typ, prefix, viewer).Scan(&id); err != nil {
			t.Fatal(err)
		}
		conversations = append(conversations, id)
		exec("INSERT INTO conversation_members(conversation_id,user_id) SELECT $1,id FROM unnest($2::bigint[]) u(id)", id, members)
		return id
	}
	for _, i := range []int{3, 21} {
		conversation("direct", []int64{viewer, ids[i]})
	}
	var groups []int64
	for g := 0; g < 3; g++ {
		members := []int64{viewer}
		for i, id := range ids[:27] {
			if id != viewer && (g == 0 || (g == 1 && i%2 == 0) || (g == 2 && i%3 == 0)) {
				members = append(members, id)
			}
		}
		groups = append(groups, conversation("group", members))
	}
	for i, id := range ids[:27] {
		if i%2 == 0 {
			key := presenceKey(id)
			keys = append(keys, key)
			if err := rdb.Set(ctx, key, "fixture", time.Hour).Err(); err != nil {
				t.Fatal(err)
			}
		}
	}
	secret := "suggestion-tiers-fixture"
	token, err := authx.Sign(secret, viewer, prefix, prefix)
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	h := authx.Middleware(secret, http.HandlerFunc(s.suggestUsers))
	type person struct {
		ID                            int64
		Username, DisplayName, Reason string
		Online                        bool
		MutualGroups                  int
		MutualFriendsCount            *int64
	}
	type ranked struct{ i, groups int }
	check := func(groupCount func(int) int) {
		t.Helper()
		var want []ranked
		for i := 0; i < 27; i++ {
			switch i {
			case 1, 2, 3, 4, 12, 21, 24, 25:
				continue
			}
			want = append(want, ranked{i, groupCount(i)})
		}
		slices.SortFunc(want, func(a, b ranked) int {
			if a.groups != b.groups {
				return b.groups - a.groups
			}
			return b.i - a.i
		})
		r := httptest.NewRequest("GET", "/api/users/suggestions", nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		trace.queries.Store(0)
		redisTrace.trips.Store(0)
		redisTrace.commands.Store(0)
		h.ServeHTTP(w, r)
		if w.Code != 200 {
			t.Fatalf("status %d: %s", w.Code, w.Body.String())
		}
		var got []person
		if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil || len(got) != 10 {
			t.Fatalf("page %d %v", len(got), err)
		}
		if n := trace.queries.Load(); n != 2 {
			t.Fatalf("SQL count %d, want 2", n)
		}
		eligible := int64(0)
		for j, p := range got {
			i, g := want[j].i, want[j].groups
			if (i+1)%5 != 0 {
				eligible++
			}
			reason := "Gợi ý trên ChatNet"
			if g == 1 {
				reason = "1 nhóm chung"
			} else if g > 1 {
				reason = fmt.Sprintf("%d nhóm chung", g)
			}
			mutual := int64(0)
			if i == 6 {
				mutual = 1
			}
			name := fmt.Sprintf("%s%d", prefix, i+1)
			if p.ID != ids[i] || p.Username != name || p.DisplayName != name || p.MutualGroups != g || p.Reason != reason || p.Online != (i%2 == 0 && (i+1)%5 != 0) || p.MutualFriendsCount == nil || *p.MutualFriendsCount != mutual {
				t.Fatalf("rank %d: got %+v want actor %d groups %d mutual %d", j, p, i, g, mutual)
			}
		}
		if n := redisTrace.trips.Load(); n != 1 || redisTrace.commands.Load() != eligible {
			t.Fatalf("presence reads: %d trips, %d commands, want 1/%d", n, redisTrace.commands.Load(), eligible)
		}
	}
	// Full page, partial shared page, then zero shared groups.
	check(func(i int) int {
		n := 1
		if i%2 == 0 {
			n++
		}
		if i%3 == 0 {
			n++
		}
		return n
	})
	exec("DELETE FROM conversation_members WHERE user_id=$1 AND conversation_id=ANY($2::bigint[])", viewer, groups[1:])
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id<>$2 AND user_id<>ALL($3::bigint[])", groups[0], viewer, []int64{ids[6], ids[8], ids[10]})
	check(func(i int) int {
		if i == 6 || i == 8 || i == 10 {
			return 1
		}
		return 0
	})
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", groups[0], viewer)
	check(func(int) int { return 0 })
	// Search still allows accepted/direct contacts, but not blocks or self.
	// The hidden account is discoverable by exact email only, without a presence read.
	search := func(s *server, q string) []person {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/users/search?q="+url.QueryEscape(q), nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		redisTrace.trips.Store(0)
		redisTrace.commands.Store(0)
		authx.Middleware(secret, http.HandlerFunc(s.searchUsers)).ServeHTTP(w, r)
		var got []person
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil {
			t.Fatalf("search status %d: %s", w.Code, w.Body.String())
		}
		return got
	}
	var expected []int
	for i := range ids {
		if i == 1 || i == 4 || i == 12 || i == 25 {
			continue
		}
		expected = append(expected, i)
	}
	slices.SortFunc(expected, func(a, b int) int {
		return strings.Compare(fmt.Sprintf("%s%d", prefix, a+1), fmt.Sprintf("%s%d", prefix, b+1))
	})
	got := search(s, prefix)
	if len(got) != 20 {
		t.Fatalf("search page %d", len(got))
	}
	var eligible int64
	for j, p := range got {
		i := expected[j]
		if p.ID != ids[i] || p.Online != (i < 27 && i%2 == 0 && (i+1)%5 != 0) {
			t.Fatalf("search rank %d %+v", j, p)
		}
		if (i+1)%5 != 0 {
			eligible++
		}
	}
	if redisTrace.trips.Load() != 1 || redisTrace.commands.Load() != eligible {
		t.Fatalf("search presence reads %d/%d, want 1/%d", redisTrace.trips.Load(), redisTrace.commands.Load(), eligible)
	}
	got = search(s, fmt.Sprintf("%s5@example.invalid", prefix))
	if len(got) != 1 || got[0].ID != ids[4] || got[0].Online || redisTrace.trips.Load() != 0 {
		t.Fatalf("email-only hidden presence %+v trips=%d", got, redisTrace.trips.Load())
	}
	unavailable := redis.NewClient(&redis.Options{Addr: addr})
	_ = unavailable.Close()
	got = search(&server{db: db, redis: unavailable}, prefix)
	if len(got) != 20 {
		t.Fatalf("search with unavailable Redis returned %d", len(got))
	}
	for _, p := range got {
		if p.Online {
			t.Fatal("Redis failure must not expose online status")
		}
	}

}

func TestDiscoveryPresenceReplyErrorsIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	ctx := context.Background()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	base := time.Now().UnixNano()
	items := make([]map[string]any, 4)
	var keys []string
	for i := range items {
		id := base + int64(i)
		items[i] = map[string]any{"id": id, "online": false}
		key := presenceKey(id)
		keys = append(keys, key)
		if err := rdb.Set(ctx, key, "fixture", time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
	}
	defer rdb.Del(ctx, keys...)
	// Preserve successful independent EXISTS replies, hide the failed key
	// and never read the ineligible account.
	probe := &offlineBatchProbe{failExistsKey: keys[1]}
	rdb.AddHook(probe)
	s := &server{redis: rdb}
	s.addDiscoveryOnline(ctx, items, []int{0, 1, 2})
	if len(probe.batches) != 1 || !slices.Equal(probe.batches[0], keys[:3]) {
		t.Fatalf("unexpected keys %v", probe.batches)
	}
	for i, want := range []bool{true, false, true, false} {
		if items[i]["online"] != want {
			t.Fatalf("reply %d got %v", i, items[i]["online"])
		}
	}
	for _, item := range items {
		item["online"] = false
	}
	probe.failExistsKey = ""
	probe.failTransport = true
	s.addDiscoveryOnline(ctx, items, []int{0, 1, 2})
	for i, item := range items {
		if item["online"] != false {
			t.Fatalf("transport failure exposed key %d", i)
		}
	}
}
