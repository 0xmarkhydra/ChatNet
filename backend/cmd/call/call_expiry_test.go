package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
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

func TestExpireRingingCallsBatchedIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	qt := &expiryQueryTrace{}
	cfg.ConnConfig.Tracer = qt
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
	rt := &expiryRedisTrace{}
	rdb.AddHook(rt)
	s := &server{db: db, redis: rdb}
	prefix := fmt.Sprintf("exp_%d", time.Now().UnixNano())
	var users [2]int64
	var convs []int64
	var ids []string
	defer func() {
		c := context.Background()
		if _, err := db.Exec(c, `DELETE FROM call_revocations WHERE call_id=ANY($1::varchar[])`, ids); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(c, `DELETE FROM conversations WHERE id=ANY($1::bigint[])`, convs); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(c, `DELETE FROM users WHERE id=ANY($1::bigint[])`, users[:]); err != nil {
			t.Error(err)
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	create := func(status string, created time.Time) string {
		t.Helper()
		var conv int64
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','expired call fixture',$1) RETURNING id`, users[0]).Scan(&conv); err != nil {
			t.Fatal(err)
		}
		convs = append(convs, conv)
		exec(`INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')`, conv, users[0], users[1])
		id := fmt.Sprintf("%s_%d", prefix, len(ids))
		ids = append(ids, id)
		exec(`INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,created_at) VALUES($1,$2,$3,'audio',$4,$1,$5)`, id, conv, users[0], status, created)
		exec(`INSERT INTO call_participants(call_id,user_id,role) VALUES($1,$2,'host'),($1,$3,'participant')`, id, users[0], users[1])
		return id
	}
	old := time.Now().Add(-2 * ringTimeout)
	for range 259 {
		create("ringing", old)
	}
	expired := append([]string(nil), ids...)
	fresh := create("ringing", time.Now())
	active := create("active", old)
	originalLeft := time.Now().Add(-time.Minute).UTC().Truncate(time.Microsecond)
	exec(`UPDATE call_participants SET left_at=$3 WHERE call_id=$1 AND user_id=$2`, expired[0], users[1], originalLeft)
	channels := []string{authx.UserChannel(users[0]), authx.UserChannel(users[1])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	qt.queries.Store(0)
	rt.trips.Store(0)
	rt.commands.Store(0)
	var wg sync.WaitGroup
	for range 2 {
		wg.Add(1)
		go func() { defer wg.Done(); s.expireRingingCalls(ctx) }()
	}
	wg.Wait()
	if qt.queries.Load() > 8 || rt.trips.Load() > 3 || rt.commands.Load() != int64(len(expired)*len(channels)) {
		t.Fatalf("SQL=%d Redis trips=%d commands=%d", qt.queries.Load(), rt.trips.Load(), rt.commands.Load())
	}
	check := func(callIDs []string, wantStatus string, wantRevocations, wantOpen int) {
		t.Helper()
		var count, queued, open int
		if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM call_sessions WHERE id=ANY($1::varchar[]) AND status=$2),(SELECT count(*) FROM call_revocations WHERE call_id=ANY($1::varchar[]) AND reason='call_finished'),(SELECT count(*) FROM call_participants WHERE call_id=ANY($1::varchar[]) AND left_at IS NULL)`, callIDs, wantStatus).Scan(&count, &queued, &open); err != nil || count != len(callIDs) || queued != wantRevocations || open != wantOpen {
			t.Fatalf("status=%s count=%d queued=%d open=%d err=%v", wantStatus, count, queued, open, err)
		}
	}
	check(expired, "cancelled", len(expired), 0)
	check([]string{fresh}, "ringing", 0, 2)
	check([]string{active}, "active", 0, 2)
	var left time.Time
	if err := db.QueryRow(ctx, `SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2`, expired[0], users[1]).Scan(&left); err != nil || !left.Equal(originalLeft) {
		t.Fatalf("original left_at=%v err=%v", left, err)
	}
	// All expiry publishers have returned before this marker is sent. Stop
	// only after the marker, checking every expected (channel, call) pair.
	checkEvents := func(callIDs ...string) {
		t.Helper()
		expected := map[string]int64{}
		for _, id := range callIDs {
			var conv int64
			for i, fixtureID := range ids {
				if fixtureID == id {
					conv = convs[i]
					break
				}
			}
			if conv == 0 {
				t.Fatal("unknown fixture call")
			}
			for _, channel := range channels {
				expected[channel+"/"+id] = conv
			}
		}
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "expiry-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal("missing expiry marker or committed event", err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var e callEvent
			if err := json.Unmarshal([]byte(msg.Payload), &e); err != nil || e.Type != "call.ended" || e.Call == nil || e.Call.Status != "cancelled" || e.Call.EndedAt == nil || e.Call.ID != e.CallID || e.Call.RoomName != "" {
				t.Fatal("invalid expiry event", err)
			}
			key := msg.Channel + "/" + e.CallID
			conv, ok := expected[key]
			if !ok || e.ConversationID != conv || e.Call.ConversationID != conv {
				t.Fatalf("unexpected or duplicate expiry event %s", key)
			}
			delete(expected, key)
		}
		if len(expected) != 0 {
			t.Fatalf("missing %d expiry events", len(expected))
		}
	}
	checkEvents(expired...)
	s.expireRingingCalls(ctx)
	checkEvents()
	// Force the durable revocation enqueue to fail for one fixture call; the entire transaction must roll back.
	failA, failB := create("ringing", old), create("ringing", old)
	fn := pgx.Identifier{prefix + "_fail"}.Sanitize()
	tr := pgx.Identifier{prefix + "_trigger"}.Sanitize()
	exec(fmt.Sprintf(`CREATE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.call_id='%s' THEN RAISE EXCEPTION 'fixture enqueue failure'; END IF; RETURN NEW; END $$`, fn, failB))
	defer db.Exec(context.Background(), "DROP FUNCTION IF EXISTS "+fn+"()")
	exec(fmt.Sprintf(`CREATE TRIGGER %s BEFORE INSERT ON call_revocations FOR EACH ROW EXECUTE FUNCTION %s()`, tr, fn))
	defer db.Exec(context.Background(), "DROP TRIGGER IF EXISTS "+tr+" ON call_revocations")
	s.expireRingingCalls(ctx)
	check([]string{failA, failB}, "ringing", 0, 4)
	checkEvents()
	exec("DROP TRIGGER " + tr + " ON call_revocations")
	s.expireRingingCalls(ctx)
	check([]string{failA, failB}, "cancelled", 2, 0)
	checkEvents(failA, failB)
	s.expireRingingCalls(ctx)
	checkEvents()

}

func TestReapExpiredCallsStopsOnCancelledContext(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	(&server{}).reapExpiredCalls(ctx)
}
