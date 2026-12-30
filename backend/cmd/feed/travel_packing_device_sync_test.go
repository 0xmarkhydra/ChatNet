package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelPackingDeviceSyncIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	app := fmt.Sprintf("packing_recovery_%d", time.Now().UnixNano())
	cfg.ConnConfig.RuntimeParams["application_name"] = app
	cfg.MaxConns = 6
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, sql, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var users [3]int64
	var names [3]string
	var tokens [4]string
	stamp := time.Now().UnixNano()
	for i := range users {
		names[i] = fmt.Sprintf("packing_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
		session := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "packing-recovery-fixture-"+session, users[i], session)
		tokens[i], err = authx.Sign("packing-recovery-fixture", users[i], names[i], names[i], session)
		if err != nil {
			t.Fatal(err)
		}
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", users[i], session)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", users[i], session)
		if n, err := rdb.Exists(ctx, active, revoked).Result(); err != nil || n != 0 {
			t.Fatal("fixture session cache already occupied", err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, active, revoked).Err(); err != nil {
				t.Error(err)
			}
		})
	}
	// A separate JWT session represents the second device of the trip owner.
	secondSession := uuid.NewString()
	exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "packing-second-device-"+secondSession, users[0], secondSession)
	tokens[3], err = authx.Sign("packing-recovery-fixture", users[0], names[0], names[0], secondSession)
	if err != nil {
		t.Fatal(err)
	}
	active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", users[0], secondSession)
	revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", users[0], secondSession)
	if n, e := rdb.Exists(ctx, active, revoked).Result(); e != nil || n != 0 {
		t.Fatal("fixture second session cache unavailable", e)
	}
	t.Cleanup(func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if e := rdb.Del(c, active, revoked).Err(); e != nil {
			t.Error(e)
		}
	})
	for _, user := range users {
		pattern := fmt.Sprintf("chatnet:rate:feed:travel-packing-write:*:%d", user)
		initial := rdb.Scan(ctx, 0, pattern, 100).Iterator()
		if initial.Next(ctx) || initial.Err() != nil {
			t.Fatal("fixture packing rate key occupied", initial.Err())
		}
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			it := rdb.Scan(c, 0, pattern, 100).Iterator()
			var keys []string
			for it.Next(c) {
				keys = append(keys, it.Val())
			}
			if e := it.Err(); e != nil {
				t.Error(e)
				return
			}
			if len(keys) > 0 {
				if e := rdb.Del(c, keys...).Err(); e != nil {
					t.Error(e)
				}
			}
		})
	}
	trip := uuid.NewString()
	exec(t, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'packing recovery fixture','fixture destination','2026-12-25','2026-12-30')", users[0], trip)
	cleanupSQL(t, "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", users[0], trip)
	exec(t, "INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,true)", users[0], trip, users[1])
	s := &server{db: db, redis: rdb, jwtSecret: "packing-recovery-fixture"}
	mux := http.NewServeMux()
	s.mountTravelPacking(mux)
	owner := fmt.Sprintf("/api/feed/travel/me/trips/%s/packing", trip)
	member := fmt.Sprintf("/api/feed/travel/shared/%s/%s/packing", names[0], trip)
	serve := func(c context.Context, actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(c)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(t *testing.T, actor int, method, path, body string, want int) []byte {
		t.Helper()
		w := serve(ctx, actor, method, path, body)
		if w.Code != want {
			t.Fatalf("actor=%d method=%s HTTP%d want%d", actor, method, w.Code, want)
		}
		return w.Body.Bytes()
	}
	a, b, c := uuid.NewString(), uuid.NewString(), uuid.NewString()
	call(t, 0, http.MethodPut, owner+"/"+a, `{"name":"Áo khoác 🧳","packed":true}`, 200)
	call(t, 0, http.MethodPut, owner+"/"+b, `{"name":"Vé","packed":false}`, 200)
	call(t, 0, http.MethodPut, owner+"/"+c, `{"name":"Sạc pin","packed":true}`, 200)
	call(t, 1, http.MethodPut, member+"/"+b, `{"name":"Personal item","packed":true}`, 200)
	memberBefore := call(t, 1, http.MethodGet, member, "", 200)
	check := func(t *testing.T, want []packingItem, packed int) []byte {
		t.Helper()
		raw := call(t, 0, http.MethodGet, owner, "", 200)
		if !bytes.Equal(raw, call(t, 3, http.MethodGet, owner, "", 200)) {
			t.Fatal("owner sessions see different lists")
		}
		if !bytes.Equal(memberBefore, call(t, 1, http.MethodGet, member, "", 200)) {
			t.Fatal("member's same-ID item changed")
		}
		call(t, 2, http.MethodGet, member, "", 404)
		var got packingList
		if e := json.Unmarshal(raw, &got); e != nil || got.TotalCount != len(want) || len(got.Items) != len(want) || got.PackedCount != packed {
			t.Fatal("packing counts differ", e)
		}
		for i, v := range want {
			if got.Items[i] != v {
				t.Fatalf("item %d differs", i)
			}
		}
		return raw
	}
	durable := func(t *testing.T) string {
		t.Helper()
		var raw string
		if e := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY user_id,position,id),'[]'::jsonb)::text FROM travel_packing_items i WHERE trip_owner_id=$1 AND trip_id=$2::uuid`, users[0], trip).Scan(&raw); e != nil {
			t.Fatal(e)
		}
		return raw
	}
	order := func(ids ...string) string {
		raw, e := json.Marshal(map[string]any{"itemIds": ids})
		if e != nil {
			t.Fatal(e)
		}
		return string(raw)
	}
	initial := []packingItem{{ID: a, Name: "Áo khoác 🧳", Packed: true, Position: 0}, {ID: b, Name: "Vé", Position: 1}, {ID: c, Name: "Sạc pin", Packed: true, Position: 2}}
	before := check(t, initial, 2)
	durableBefore := durable(t)
	t.Run("reorder commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("packing_reorder_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture packing commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON travel_packing_items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.trip_owner_id=%d AND NEW.trip_id='%s'::uuid AND NEW.user_id=%d AND NEW.id='%s'::uuid) EXECUTE FUNCTION %s()", ident, users[0], trip, users[0], b, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON travel_packing_items")
		call(t, 3, http.MethodPut, owner+"/order", order(c, b, a), 503)
		if !bytes.Equal(before, check(t, initial, 2)) || durable(t) != durableBefore {
			t.Fatal("failed reorder changed durable packing list")
		}
	})
	if t.Failed() {
		return
	}
	call(t, 3, http.MethodPut, owner+"/order", order(c, b, a), 200)
	reordered := []packingItem{initial[2], initial[1], initial[0]}
	for i := range reordered {
		reordered[i].Position = i
	}
	check(t, reordered, 2)
	t.Run("concurrent delete and stale reorder", func(t *testing.T) {
		// Hold a separate advisory lock in a test transaction. A scoped
		// deferred DELETE trigger pauses the first device at COMMIT while
		// its real packing lock remains held.
		ident := pgx.Identifier{fmt.Sprintf("packing_delete_gate_%d", stamp)}.Sanitize()
		exec(t, fmt.Sprintf("CREATE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN PERFORM pg_advisory_xact_lock(%d::bigint); RETURN OLD; END $$", ident, stamp))
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER DELETE ON travel_packing_items DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.trip_owner_id=%d AND OLD.trip_id='%s'::uuid AND OLD.user_id=%d AND OLD.id='%s'::uuid) EXECUTE FUNCTION %s()", ident, users[0], trip, users[0], b, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON travel_packing_items")
		barrier, e := db.Begin(ctx)
		if e != nil {
			t.Fatal(e)
		}
		defer barrier.Rollback(context.Background())
		if _, e = barrier.Exec(ctx, "SELECT pg_advisory_xact_lock($1::bigint)", stamp); e != nil {
			t.Fatal(e)
		}
		cctx, stop := context.WithTimeout(ctx, 12*time.Second)
		var wg sync.WaitGroup
		defer func() { stop(); _ = barrier.Rollback(context.Background()); wg.Wait() }()
		first, second := make(chan int, 1), make(chan int, 1)
		wg.Add(1)
		go func() { defer wg.Done(); first <- serve(cctx, 0, http.MethodDelete, owner+"/"+b, "").Code }()
		waiters := func(want int) {
			t.Helper()
			for {
				var count int
				if e := db.QueryRow(cctx, "SELECT count(*) FROM pg_stat_activity WHERE application_name=$1 AND wait_event_type='Lock' AND wait_event='advisory'", app).Scan(&count); e != nil {
					t.Fatal(e)
				}
				if count >= want {
					return
				}
				select {
				case <-cctx.Done():
					t.Fatalf("advisory barrier waiters=%d want=%d", count, want)
				case <-time.After(10 * time.Millisecond):
				}
			}
		}
		waiters(1)
		staleOrder := order(a, b, c)
		wg.Add(1)
		go func() { defer wg.Done(); second <- serve(cctx, 3, http.MethodPut, owner+"/order", staleOrder).Code }()
		waiters(2)
		if e = barrier.Commit(cctx); e != nil {
			t.Fatal(e)
		}
		select {
		case code := <-first:
			if code != 200 {
				t.Fatalf("delete HTTP%d want200", code)
			}
		case <-cctx.Done():
			t.Fatal("delete timed out")
		}
		select {
		case code := <-second:
			if code != 409 {
				t.Fatalf("stale reorder HTTP%d want409", code)
			}
		case <-cctx.Done():
			t.Fatal("stale reorder timed out")
		}
	})
	if t.Failed() {
		return
	}
	remaining := []packingItem{reordered[0], reordered[2]}
	check(t, remaining, 2)
	call(t, 3, http.MethodPut, owner+"/order", order(a, c), 200)
	final := []packingItem{remaining[1], remaining[0]}
	for i := range final {
		final[i].Position = i
	}
	check(t, final, 2)
	var count int
	if e := db.QueryRow(ctx, "SELECT count(*) FROM travel_packing_items WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 AND id=$4::uuid", users[0], trip, users[0], b).Scan(&count); e != nil || count != 0 {
		t.Fatalf("stale reorder resurrected deleted item: %d %v", count, e)
	}
	t.Run("partial_edits_and_position_boundary", func(t *testing.T) {
		// Devices may send just the field they edited; the other fields
		// must not revert to zero values when requests alternate.
		want := append([]packingItem(nil), final...)
		call(t, 0, http.MethodPut, owner+"/"+a, `{"position":1000000000}`, 200)
		want[0].Position = 1000000000
		want[0], want[1] = want[1], want[0]
		check(t, want, 2)
		call(t, 3, http.MethodPut, owner+"/"+a, `{"name":"  Áo mưa 日本語 🧳  "}`, 200)
		want[1].Name = "Áo mưa 日本語 🧳"
		check(t, want, 2)
		for _, actor := range []int{0, 3} {
			call(t, actor, http.MethodPut, owner+"/"+a, `{"packed":false}`, 200)
			want[1].Packed = false
			check(t, want, 1)
		}
		before := durable(t)
		for _, body := range []string{
			`{"position":-1}`, `{"position":1000000001}`,
			`{"name":"   "}`,
		} {
			call(t, 3, http.MethodPut, owner+"/"+a, body, 400)
			if durable(t) != before {
				t.Fatal("invalid partial edit changed packing rows")
			}
		}
		call(t, 0, http.MethodPut, owner+"/"+a, `{"position":0}`, 200)
		want[1].Position = 0
		want[0], want[1] = want[1], want[0]
		check(t, want, 1)
		before = durable(t)
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if durable(t) != before {
			t.Fatal("migration changed partially edited packing rows")
		}
		check(t, want, 1)
	})
}
