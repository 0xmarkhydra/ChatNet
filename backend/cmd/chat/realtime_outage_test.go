package main

import (
	"bufio"
	"context"
	"fmt"
	"io"
	"net"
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

// A heartbeat lookup failure is not proof of revocation. The stream must
// close without a false sign-out or presence disclosure, and reconnect when
// the database becomes reachable. Contrast this with actual revocation.
func TestRealtimeHeartbeatDatabaseOutageIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid disposable database configuration")
	}
	local := func(host string) bool { return host == "localhost" || net.ParseIP(host).IsLoopback() }
	if (!strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it") || !local(cfg.ConnConfig.Host) || !presenceTestLoopbackAddress(addr) {
		t.Fatal("requires loopback disposable PostgreSQL and Redis")
	}
	for _, fallback := range cfg.ConnConfig.Fallbacks {
		if !local(fallback.Host) {
			t.Fatal("nonlocal database fallback")
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	var actual string
	if err = db.QueryRow(ctx, "SELECT current_database()").Scan(&actual); err != nil || actual != cfg.ConnConfig.Database {
		t.Fatal("fixture database mismatch")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr, ContextTimeoutEnabled: true})
	t.Cleanup(func() { rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	for i := range ids {
		name := "heartbeat_" + strings.ReplaceAll(uuid.NewString(), "-", "")
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1||'@example.invalid',$1,'!',$1) RETURNING id", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		id := ids[i]
		t.Cleanup(func() {
			x, stop := context.WithTimeout(context.Background(), 10*time.Second)
			defer stop()
			if tag, err := db.Exec(x, "DELETE FROM users WHERE id=$1", id); err != nil || tag.RowsAffected() != 1 {
				t.Error("heartbeat fixture user cleanup", err)
			}
		})
	}
	if _, err = db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	sid := uuid.NewString()
	if _, err = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,session_id,user_id,expires_at) VALUES($1,$2::uuid,$3,NOW()+INTERVAL '1 hour')", sid, sid, ids[0]); err != nil {
		t.Fatal(err)
	}
	const secret = "heartbeat-fixture"
	token, err := authx.Sign(secret, ids[0], "heartbeat", "heartbeat", sid)
	if err != nil {
		t.Fatal(err)
	}
	active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[0], sid)
	revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[0], sid)
	presence := presenceKey(ids[0])
	streamKey := realtimeStreamKey(ids[0])
	keys := []string{active, revoked, presence, presence + ":streams", presence + ":offlineSince", streamKey}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("fixture Redis keys not empty", err)
	}
	t.Cleanup(func() {
		x, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		if err := rdb.Del(x, keys...).Err(); err != nil {
			t.Error("heartbeat fixture key cleanup", err)
		}
	})
	friend := rdb.Subscribe(ctx, userChannel(ids[1]))
	defer friend.Close()
	if _, err = friend.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	events := friend.Channel()
	checkPresence := func(want int) {
		t.Helper()
		marker := "heartbeat-fixture-" + uuid.NewString()
		d, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		if n, err := rdb.Publish(d, userChannel(ids[1]), marker).Result(); err != nil || n < 1 {
			t.Fatal("presence marker", err)
		}
		count := 0
		for {
			select {
			case msg, ok := <-events:
				if !ok || msg == nil {
					t.Fatal("friend event channel closed")
				}
				if msg.Payload == marker {
					if count != want {
						t.Fatalf("presence events=%d want=%d", count, want)
					}
					return
				}
				if msg.Payload != `{"type":"presence.changed"}` {
					t.Fatal("unexpected presence payload")
				}
				count++
			case <-d.Done():
				t.Fatal("presence marker timeout")
			}
		}
	}
	serving, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer serving.Close()
	connect := func(pool *pgxpool.Pool) (*httptest.Server, *http.Response, *bufio.Reader) {
		t.Helper()
		s := &server{db: pool, redis: rdb}
		web := httptest.NewServer(authx.CachedSessionMiddleware(secret, pool, rdb, http.HandlerFunc(s.events)))
		t.Cleanup(web.Close)
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, web.URL+"/api/events", nil)
		if err != nil {
			t.Fatal(err)
		}
		req.Header.Set("Authorization", "Bearer "+token)
		resp, err := web.Client().Do(req)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { resp.Body.Close() })
		if resp.StatusCode != 200 {
			t.Fatalf("SSE status %d", resp.StatusCode)
		}
		reader := bufio.NewReader(resp.Body)
		first, err := reader.ReadString('\n')
		if err != nil || first != ": connected\n" {
			t.Fatal("missing connected marker", err)
		}
		blank, err := reader.ReadString('\n')
		if err != nil || blank != "\n" {
			t.Fatal("incomplete connected event", err)
		}
		return web, resp, reader
	}
	web, resp, reader := connect(serving)
	started := time.Now()
	checkPresence(1)
	if deadline, err := rdb.Get(ctx, active).Int64(); err != nil || deadline <= time.Now().UnixMilli() || deadline > time.Now().Add(10*time.Second).UnixMilli() {
		t.Fatal("positive session cache deadline missing or invalid", err)
	}
	// No production outage: only this stream's separate service pool closes.
	// Force the next real heartbeat to query the authoritative session store.
	serving.Close()
	if err = rdb.Del(ctx, active).Err(); err != nil {
		t.Fatal(err)
	}
	rest, err := io.ReadAll(reader)
	if err != nil || ctx.Err() != nil || len(rest) != 0 {
		t.Fatal("DB outage did not close stream cleanly without revocation", err)
	}
	if time.Since(started) < 4*time.Second {
		t.Fatal("stream closed before the heartbeat")
	}
	resp.Body.Close()
	web.Close()
	checkPresence(0)
	if n, err := rdb.Exists(ctx, presence, presence+":streams", revoked).Result(); err != nil || n != 0 {
		t.Fatal("stale presence or false revocation marker", err)
	}
	if since, err := rdb.Get(ctx, presence+":offlineSince").Int64(); err != nil || time.Since(time.Unix(since, 0)).Abs() > 5*time.Second {
		t.Fatal("offline lease not updated", err)
	}
	var valid bool
	if err = db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM auth_sessions WHERE session_id=$1::uuid AND user_id=$2 AND expires_at>NOW())", sid, ids[0]).Scan(&valid); err != nil || !valid {
		t.Fatal("outage revoked durable session")
	}
	// A recovered healthy pool accepts the same session. A real revocation
	// must instead produce the explicit event signal and terminate the stream.
	// A fresh connection starts at the latest replay ID; seed a synthetic
	// historical event so the terminal frame must carry a nonzero cursor.
	cursor, err := rdb.XAdd(ctx, &redis.XAddArgs{Stream: streamKey, Values: map[string]any{"data": `{"type":"presence.changed"}`}}).Result()
	if err != nil || cursor == "0-0" {
		t.Fatal("fixture replay cursor", err)
	}
	web, resp, reader = connect(db)
	checkPresence(1)
	if _, err = db.Exec(ctx, "DELETE FROM auth_sessions WHERE session_id=$1::uuid AND user_id=$2", sid, ids[0]); err != nil {
		t.Fatal(err)
	}
	if err = authx.InvalidateSessions(ctx, rdb, ids[0], sid); err != nil {
		t.Fatal(err)
	}
	if err = rdb.Publish(ctx, userChannel(ids[0]), authx.SessionRevocationSignal).Err(); err != nil {
		t.Fatal(err)
	}
	rest, err = io.ReadAll(reader)
	if err != nil || ctx.Err() != nil || string(rest) != fmt.Sprintf("id: %s\nevent: session-revoked\ndata: {}\n\n", cursor) {
		t.Fatal("actual revocation did not close stream with explicit signal", err)
	}
	resp.Body.Close()
	web.Close()
	checkPresence(1)
	if n, err := rdb.Exists(ctx, presence, presence+":streams", active).Result(); err != nil || n != 0 {
		t.Fatal("presence or session cache stale after revocation", err)
	}
	t.Log("heartbeat outage: clean EOF without false revocation; recovered session accepted; actual revocation signaled")
}
