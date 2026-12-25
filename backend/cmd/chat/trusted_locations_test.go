package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTrustedLocationIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal("repeat migration", err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "trusted-location-fixture"
	var ids [5]int64
	var tokens, sids [5]string
	for i := range ids {
		name := fmt.Sprintf("tl_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sids[i] = uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sids[i])
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sids[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	for i := 1; i <= 3; i++ {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[0], ids[i])
	}
	grant := func(i int, location bool) {
		t.Helper()
		exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,status,requested_safety,requested_location,receive_safety,receive_location,accepted_at) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),'accepted',TRUE,TRUE,TRUE,$3,NOW())", ids[0], ids[i], location)
	}
	grant(1, true)
	grant(2, false)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	build := func(s *server) *http.ServeMux {
		mux := http.NewServeMux()
		s.registerTrustedLocations(mux)
		s.registerTrustedContacts(mux)
		return mux
	}
	mux := build(s)
	const base = "/api/chat/trusted-location"
	peer := fmt.Sprintf("%s/%d", base, ids[0])
	const point = `{"latitude":12.34,"longitude":56.78}`
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s actor%d: %d want %d: %s", method, path, actor, w.Code, status, w.Body.String())
		}
		if status == 200 || status == 201 {
			if w.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("cacheable location")
			}
		}
		return w.Body.Bytes()
	}
	rowCount := func(want int) {
		t.Helper()
		var n int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM trusted_live_locations WHERE owner_id=$1", ids[0]).Scan(&n); err != nil || n != want {
			t.Fatalf("location rows=%d want=%d: %v", n, want, err)
		}
	}
	start := func() trustedLocation {
		t.Helper()
		var v trustedLocation
		if err := json.Unmarshal(call(0, "POST", base, point, 201), &v); err != nil {
			t.Fatal(err)
		}
		if !v.Active || v.Coordinates == nil || v.ExpiresAt == nil || v.UpdatedAt == nil || v.ExpiresAt.Sub(*v.UpdatedAt) != 2*time.Hour || len(v.RecipientIDs) == 0 {
			t.Fatal("bad active location", v)
		}
		return v
	}
	active := func(actor int, path string) trustedLocation {
		t.Helper()
		var v trustedLocation
		if err := json.Unmarshal(call(actor, "GET", path, "", 200), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	call(-1, "POST", base, point, 401)
	call(0, "POST", base, `{"latitude":12,"longitude":56,"durationMinutes":121}`, 400)
	call(4, "POST", base, point, 403)
	initial := start()
	if len(initial.RecipientIDs) != 1 || initial.RecipientIDs[0] != ids[1] {
		t.Fatal("wrong recipients")
	}
	call(0, "POST", base, point, 409)
	if v := active(1, peer); !v.Active || len(v.RecipientIDs) != 0 || *v.Coordinates.Latitude != 12.34 {
		t.Fatal("incorrect recipient view")
	}
	call(2, "GET", peer, "", 404)
	call(3, "GET", peer, "", 404)
	call(4, "GET", peer, "", 404)
	call(1, "PUT", base, point, 409)
	grant(3, true)
	call(3, "GET", peer, "", 404) // no automatic grant mid-share
	call(0, "PUT", base, point, 429)
	exec("UPDATE trusted_live_locations SET updated_at=NOW()-interval '6 seconds' WHERE owner_id=$1", ids[0])
	call(0, "PUT", base, `{"latitude":20,"longitude":21}`, 204)
	v := active(0, base)
	if !v.ExpiresAt.Equal(*initial.ExpiresAt) || *v.Coordinates.Latitude != 20 {
		t.Fatal("update changed expiration or did not persist")
	}
	if os.Getenv("CHATNET_TEST_TRUSTED_REDIS_RESTART") == "1" {
		if addr != "chatnet-sovo-local-redis-1:16391" {
			t.Fatal("restart requires isolated test Redis")
		}
		if e := rdb.Set(ctx, "miku-agent120-restart-ready", "1", 0).Err(); e != nil {
			t.Fatal(e)
		}
		deadline := time.Now().Add(25 * time.Second)
		restarted := false
		for time.Now().Before(deadline) {
			time.Sleep(100 * time.Millisecond)
			if e := rdb.Get(ctx, "miku-agent120-restart-ready").Err(); e == redis.Nil && rdb.Ping(ctx).Err() == nil {
				restarted = true
				break
			}
		}
		if !restarted {
			t.Fatal("isolated Redis not restarted")
		}
		if v := active(1, peer); *v.Coordinates.Latitude != 20 {
			t.Fatal("restart lost location")
		}
		t.Log("isolated Redis restart verified")
	}
	// Loss of the fixture session cache and a newly connected Redis client must
	// not affect the PostgreSQL location; no shared Redis flush/restart.
	key := fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[1], sids[1])
	if err = rdb.Del(ctx, key).Err(); err != nil {
		t.Fatal(err)
	}
	fresh := redis.NewClient(&redis.Options{Addr: addr})
	defer fresh.Close()
	if err = fresh.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	mux = build(&server{db: db, redis: fresh, jwtSecret: secret})
	if v := active(1, peer); *v.Coordinates.Latitude != 20 {
		t.Fatal("cache loss lost location")
	}
	unavailable := redis.NewClient(&redis.Options{Addr: "127.0.0.1:1", DialTimeout: 100 * time.Millisecond, ReadTimeout: 100 * time.Millisecond, WriteTimeout: 100 * time.Millisecond, MaxRetries: -1})
	defer unavailable.Close()
	mux = build(&server{db: db, redis: unavailable, jwtSecret: secret})
	if v := active(1, peer); *v.Coordinates.Latitude != 20 {
		t.Fatal("Redis outage lost location")
	}
	mux = build(s)
	call(0, "DELETE", base, "", 204)
	rowCount(0)
	call(1, "GET", peer, "", 404)
	call(0, "DELETE", base, "", 204)
	if v := active(0, base); v.Active || v.Coordinates != nil {
		t.Fatal("stopped coordinates")
	}
	if v := start(); len(v.RecipientIDs) != 2 {
		t.Fatal("new consent not included")
	}
	exec("UPDATE trusted_live_locations SET expires_at=NOW()-interval '1 second' WHERE owner_id=$1", ids[0])
	call(1, "GET", peer, "", 404)
	migrationLock, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = migrationLock.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", "chatnet:schema-migrations"); err != nil {
		migrationLock.Rollback(ctx)
		t.Fatal(err)
	}
	if err = s.expireTrustedLocations(ctx); err != nil {
		migrationLock.Rollback(ctx)
		t.Fatal(err)
	}
	// A concurrent migration defers physical cleanup, not read protection.
	if err = migrationLock.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	if err = s.expireTrustedLocations(ctx); err != nil {
		t.Fatal(err)
	}
	rowCount(0)
	call(0, "PUT", base, point, 409)
	start()
	call(0, "DELETE", fmt.Sprintf("/api/users/%d/trusted-contact", ids[1]), "", 204)
	rowCount(0)
	call(3, "GET", peer, "", 404)
	grant(1, true)
	start()
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	rowCount(0)
	call(1, "GET", peer, "", 404)
	start() // remaining trusted person only
	exec("DELETE FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid", ids[0], sids[0])
	rowCount(0)
	call(3, "GET", peer, "", 404)
	// A warm positive cache still cannot activate or update a deleted session.
	r := httptest.NewRequest("POST", base, strings.NewReader(point)).WithContext(ctx)
	r.Header.Set("Authorization", "Bearer "+tokens[0])
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, r)
	if w.Code != 401 && w.Code != 403 {
		t.Fatal("revoked session started location", w.Code)
	}
	rowCount(0)
}
