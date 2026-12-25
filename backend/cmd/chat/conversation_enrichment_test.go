package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestConversationListPeerEnrichmentIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	cfg.MaxConns = 1
	qt := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = qt
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("peerlist_%d", time.Now().UnixNano())
	var users, convs []int64
	var keys []string
	defer func() {
		cleanup := context.Background()
		if len(keys) > 0 {
			if err := rdb.Del(cleanup, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
		if _, err := db.Exec(cleanup, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", convs); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(cleanup, "DELETE FROM users WHERE id=ANY($1::bigint[])", users); err != nil {
			t.Error(err)
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	user := func(i int) int64 {
		t.Helper()
		name := fmt.Sprintf("%s_%d", prefix, i)
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name,show_online_status) VALUES($1,$2,'!',$3,true) RETURNING id`, name+"@example.invalid", name, fmt.Sprintf(" Display %d ", i)).Scan(&id); err != nil {
			t.Fatal(err)
		}
		users = append(users, id)
		return id
	}
	viewer := user(0)
	token, err := authx.Sign("fixture-only", viewer, prefix+"_0", "viewer")
	if err != nil {
		t.Fatal(err)
	}
	direct := make([]int64, 105)
	for i := range direct {
		peer := user(i + 1)
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`, fmt.Sprintf("%d:%d", viewer, peer), viewer).Scan(&id); err != nil {
			t.Fatal(err)
		}
		convs = append(convs, id)
		direct[i] = id
		exec(`INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)`, id, viewer, peer)
		key := presenceKey(peer)
		keys = append(keys, key)
		// Use a non-string key too: EXISTS must not be replaced with MGET.
		if i == 0 {
			if err := rdb.SAdd(ctx, key, "present").Err(); err != nil {
				t.Fatal(err)
			}
		} else if i != 4 {
			if err := rdb.Set(ctx, key, "1", time.Minute*5).Err(); err != nil {
				t.Fatal(err)
			}
		}
	}
	for _, i := range []int{0, 1} {
		peer := users[i+1]
		status := "accepted"
		if i == 1 {
			status = "pending"
		}
		exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,$3)`, viewer, peer, status)
		exec(`INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname) VALUES($1,$2,' Nickname ')`, viewer, peer)
	}
	exec(`UPDATE users SET show_online_status=false WHERE id=$1`, users[3])
	exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)`, viewer, users[4], users[6])
	exec(`UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2`, direct[6], viewer)
	var group, saved, missing, foreign int64
	for _, spec := range []struct {
		id         *int64
		typ, name  string
		owner      int64
		key        *string
		savedOwner *int64
	}{
		{&group, "group", "Group", viewer, nil, nil},
		{&saved, "direct", "Saved Messages", viewer, new(string), &viewer},
		{&missing, "direct", "Missing peer", viewer, new(string), nil},
		{&foreign, "group", "Private other group", users[1], nil, nil},
	} {
		if spec.key != nil {
			*spec.key = prefix + spec.name
		}
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by,direct_key,saved_owner_id) VALUES($1,$2,$3,$4,$5) RETURNING id`, spec.typ, spec.name, spec.owner, spec.key, spec.savedOwner).Scan(spec.id); err != nil {
			t.Fatal(err)
		}
		convs = append(convs, *spec.id)
		exec(`INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)`, *spec.id, spec.owner)
	}
	exec(`INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)`, group, users[1])
	s := &server{db: db, redis: rdb}
	list := func(path string) ([]conversation, int64, int64, int64) {
		t.Helper()
		qt.queries.Store(0)
		rt.trips.Store(0)
		rt.commands.Store(0)
		deadline, c := context.WithTimeout(ctx, 5*time.Second)
		defer c()
		req := httptest.NewRequest(http.MethodGet, path, nil).WithContext(deadline)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware("fixture-only", http.HandlerFunc(s.listConversations)).ServeHTTP(w, req)
		var result []conversation
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("status=%d result=%s", w.Code, w.Body.String())
		}
		return result, qt.queries.Load(), rt.trips.Load(), rt.commands.Load()
	}
	got, q, trips, commands := list("/api/conversations")
	if len(got) != 107 || q != 1 || trips != 2 || commands != 101 {
		t.Fatalf("rows=%d SQL=%d Redis trips=%d commands=%d", len(got), q, trips, commands)
	}
	byID := map[int64]conversation{}
	for _, c := range got {
		byID[c.ID] = c
	}
	for i, id := range direct {
		c, ok := byID[id]
		if i == 6 {
			if ok {
				t.Fatal("locked row leaked")
			}
			continue
		}
		if !ok || c.OtherUserID == nil || *c.OtherUserID != users[i+1] {
			t.Fatalf("peer %d missing or wrong: %+v", i, c)
		}
		name := fmt.Sprintf("Display %d", i+1)
		if i == 0 {
			name = "Nickname"
		}
		online := i != 2 && i != 3 && i != 4 && i != 5
		if c.Name != name || c.Online != online || c.BlockedByMe != (i == 3) || c.BlockedByOther != (i == 5) {
			t.Fatalf("peer %d policy: %+v", i, c)
		}
	}
	for _, id := range []int64{group, saved, missing} {
		c, ok := byID[id]
		if !ok || c.OtherUserID != nil || c.Online || c.OtherUsername != "" {
			t.Fatalf("unexpected metadata: %+v", c)
		}
	}
	if byID[saved].Type != "saved" || byID[saved].Name != "Saved Messages" || byID[group].Name != "Group" || byID[missing].Name != "Missing peer" {
		t.Fatal("non-peer labels changed")
	}
	if _, ok := byID[foreign]; ok {
		t.Fatal("foreign conversation leaked")
	}
	got, q, trips, _ = list("/api/conversations?type=direct&limit=20&offset=1")
	if len(got) != 20 || q != 1 || trips != 1 {
		t.Fatalf("page rows=%d SQL=%d Redis=%d", len(got), q, trips)
	}
	got, q, trips, commands = list(fmt.Sprintf("/api/conversations?id=%d", direct[2]))
	if len(got) != 1 || got[0].Online || q != 1 || trips != 0 || commands != 0 {
		t.Fatal("hidden presence must not be queried")
	}
	s.redis = nil
	got, q, trips, _ = list(fmt.Sprintf("/api/conversations?id=%d", direct[0]))
	if len(got) != 1 || got[0].Online || got[0].Name != "Nickname" || q != 1 || trips != 0 {
		t.Fatal("missing Redis must fail closed without losing peer metadata")
	}
}
