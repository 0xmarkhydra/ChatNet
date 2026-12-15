package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// The fixture observes the synchronous Redis process hook, not Redis server
// charges or retries. AcquiredConns is meaningful here because no other
// request shares this dedicated one-connection PostgreSQL pool.
type friendPresenceProbe struct {
	pool      *pgxpool.Pool
	keys      []string
	acquired  []int32
	failedKey string
	pipelines int
}

func (p *friendPresenceProbe) DialHook(next redis.DialHook) redis.DialHook { return next }

func (p *friendPresenceProbe) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		if cmd.Name() == "exists" {
			key := fmt.Sprint(cmd.Args()[1])
			p.keys = append(p.keys, key)
			p.acquired = append(p.acquired, p.pool.Stat().AcquiredConns())
			if key == p.failedKey {
				return context.DeadlineExceeded
			}
		}
		return next(ctx, cmd)
	}
}

func (p *friendPresenceProbe) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, commands []redis.Cmder) error {
		for _, cmd := range commands {
			if cmd.Name() == "exists" {
				p.pipelines++
				break
			}
		}
		return next(ctx, commands)
	}
}

func TestFriendPresenceListCharacterizationIntegration(t *testing.T) {
	dbURL, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddr == "" {
		t.Skip("requires disposable PostgreSQL and Redis fixtures")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()

	cfg, err := pgxpool.ParseConfig(dbURL)
	if err != nil {
		t.Fatal(err)
	}
	cfg.MaxConns = 1
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()

	base := fmt.Sprintf("presence_%d", time.Now().UnixNano())
	var users []int64
	makeUser := func(label string, visible bool) int64 {
		t.Helper()
		name := base + "_" + label
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name,show_online_status)
			VALUES($1,$2,'!',$2,$3) RETURNING id`, name+"@example.com", name, visible).Scan(&id); err != nil {
			t.Fatal(err)
		}
		users = append(users, id)
		return id
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		for _, id := range users {
			if err := rdb.Del(cleanup, presenceKey(id)).Err(); err != nil {
				t.Error(err)
			}
		}
		if _, err := db.Exec(cleanup, "DELETE FROM users WHERE id = ANY($1)", users); err != nil {
			t.Error(err)
		}
	}()

	viewer := makeUser("viewer", true)
	type peer struct {
		label, status string
		show, online  bool
		outgoing      bool
		block         string
	}
	fixtures := []peer{
		{label: "friend_online", status: "accepted", show: true, online: true},
		{label: "friend_blip", status: "accepted", show: true, online: true},
		{label: "friend_offline", status: "accepted", show: true},
		{label: "friend_opt_out", status: "accepted", online: true},
		{label: "friend_blocked_by_me", status: "accepted", show: true, online: true, block: "viewer"},
		{label: "friend_blocked_by_other", status: "accepted", show: true, online: true, block: "peer"},
		{label: "request_incoming", status: "pending", show: true, online: true},
		{label: "request_outgoing", status: "pending", show: true, outgoing: true},
		{label: "request_opt_out", status: "pending", online: true},
		{label: "request_blocked", status: "pending", show: true, online: true, block: "peer"},
	}
	ids := make([]int64, 0, len(fixtures))
	for i, fixture := range fixtures {
		id := makeUser(fixture.label, fixture.show)
		ids = append(ids, id)
		lo, hi := orderedUserPair(viewer, id)
		from := id
		if fixture.outgoing {
			from = viewer
		}
		if _, err := db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status,updated_at)
			VALUES($1,$2,$3,$4,$5)`, lo, hi, from, fixture.status, time.Unix(1700000000-int64(i), 0)); err != nil {
			t.Fatal(err)
		}
		if fixture.block != "" {
			blocker, blocked := viewer, id
			if fixture.block == "peer" {
				blocker, blocked = id, viewer
			}
			if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", blocker, blocked); err != nil {
				t.Fatal(err)
			}
		}
		if fixture.online {
			if err := rdb.Set(ctx, presenceKey(id), "fixture", time.Minute).Err(); err != nil {
				t.Fatal(err)
			}
		}
	}

	s := &server{db: db, redis: rdb}
	probe := &friendPresenceProbe{pool: db, failedKey: presenceKey(ids[1])}
	rdb.AddHook(probe)
	token, err := authx.Sign("fixture", viewer, base+"_viewer", base+"_viewer")
	if err != nil {
		t.Fatal(err)
	}
	load := func(path string, handler http.HandlerFunc) []friendConnection {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware("fixture", handler).ServeHTTP(w, r)
		if w.Code != http.StatusOK {
			t.Fatalf("%s: status %d; %s", path, w.Code, w.Body.String())
		}
		var items []friendConnection
		if err := json.Unmarshal(w.Body.Bytes(), &items); err != nil {
			t.Fatal(err)
		}
		return items
	}

	type row struct {
		id             int64
		online         bool
		direction      string
		blockedByMe    bool
		blockedByOther bool
	}
	project := func(items []friendConnection, status string) []row {
		t.Helper()
		rows := make([]row, 0, len(items))
		for _, item := range items {
			if item.Status != status {
				t.Fatalf("status = %q, want %q", item.Status, status)
			}
			rows = append(rows, row{item.ID, item.Online, item.Direction, item.BlockedByMe, item.BlockedByOther})
		}
		return rows
	}

	friends := project(load("/api/friends", s.listFriends), "accepted")
	if want := []row{
		{id: ids[0], online: true}, {id: ids[1]}, {id: ids[2]}, {id: ids[3]},
		{id: ids[4], blockedByMe: true}, {id: ids[5], blockedByOther: true},
	}; !reflect.DeepEqual(friends, want) {
		t.Fatalf("accepted friend rows = %+v, want %+v", friends, want)
	}
	requests := project(load("/api/friends/requests", s.listFriendRequests), "pending")
	if want := []row{
		{id: ids[6], online: true, direction: "incoming"},
		{id: ids[7], direction: "outgoing"}, {id: ids[8], direction: "incoming"},
	}; !reflect.DeepEqual(requests, want) {
		t.Fatalf("pending request rows = %+v, want %+v", requests, want)
	}

	wantKeys := []string{presenceKey(ids[0]), presenceKey(ids[1]), presenceKey(ids[2]), presenceKey(ids[6]), presenceKey(ids[7])}
	if !reflect.DeepEqual(probe.keys, wantKeys) || probe.pipelines != 0 {
		t.Fatalf("eligible EXISTS keys = %v, pipelines = %d; want %v, 0", probe.keys, probe.pipelines, wantKeys)
	}
	if !reflect.DeepEqual(probe.acquired, []int32{1, 1, 1, 1, 1}) || db.Stat().AcquiredConns() != 0 {
		t.Fatalf("borrowed PostgreSQL connections during lookups = %v, after handlers = %d", probe.acquired, db.Stat().AcquiredConns())
	}
	t.Logf("eligible EXISTS=%d (3 friends + 2 requests), pipeline batches=0, PostgreSQL held for every lookup", len(probe.keys))
}
