package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type expiryNotifyFixture struct {
	room, message, channel int64
	users                  []int64
	want                   map[string]bool
}

func expiryNotifySetup(t testing.TB, db *pgxpool.Pool, n int, private bool) expiryNotifyFixture {
	t.Helper()
	ctx := context.Background()
	prefix := fmt.Sprintf("expnotify_%d_", time.Now().UnixNano())
	var f expiryNotifyFixture
	rows, e := db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i FROM generate_series(0,$2::int) i ORDER BY i RETURNING id`, prefix, n)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		f.users = append(f.users, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(f.users) != n+1 {
		t.Fatalf("users %d: %v", len(f.users), e)
	}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", f.users); e != nil {
			t.Error(e)
		}
	})
	owner := f.users[0]
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','expiry notification fixture',$1) RETURNING id", owner).Scan(&f.room); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", f.room); e != nil {
			t.Error(e)
		}
	})
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role)
 SELECT $1,u,CASE WHEN u=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) u`, f.room, owner, f.users[:n])
	if private {
		if e = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'private fixture',$2,true) RETURNING id", f.room, owner).Scan(&f.channel); e != nil {
			t.Fatal(e)
		}
		exec(`INSERT INTO group_channel_members(channel_id,conversation_id,user_id)
 SELECT $1,$2,u FROM unnest($3::bigint[]) WITH ORDINALITY v(u,ord) WHERE ord%2=1 AND ord>1`, f.channel, f.room, f.users[:n])
	}
	f.want = map[string]bool{}
	for i, id := range f.users[:n] {
		blocked := i == 2 || i == 3 || i > 0 && i%31 == 0
		if blocked {
			if i%2 == 0 {
				exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", owner, id)
			} else {
				exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", id, owner)
			}
		}
		if !blocked && (!private || i%2 == 0) {
			f.want[authx.UserChannel(id)] = true
		}
	}
	if e = db.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text,channel_id,expires_at,deleted_at,expiry_purged_at)
 VALUES($1,$2,'',NULLIF($3,0),NOW()-INTERVAL '1 hour',NOW(),NOW()) RETURNING id`, f.room, owner, f.channel).Scan(&f.message); e != nil {
		t.Fatal(e)
	}
	return f
}

func (f expiryNotifyFixture) marker(t testing.TB, db *pgxpool.Pool, want bool) {
	t.Helper()
	var marked bool
	if e := db.QueryRow(context.Background(), "SELECT expiry_notified_at IS NOT NULL FROM messages WHERE id=$1", f.message).Scan(&marked); e != nil || marked != want {
		t.Fatalf("marker=%v want %v: %v", marked, want, e)
	}
}
func (f expiryNotifyFixture) reset(t testing.TB, db *pgxpool.Pool) {
	t.Helper()
	if _, e := db.Exec(context.Background(), "UPDATE messages SET expiry_notified_at=NULL WHERE id=$1", f.message); e != nil {
		t.Fatal(e)
	}
}

type expiryReadFault struct{ armed, fired atomic.Bool }

func (t *expiryReadFault) TraceQueryStart(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	if strings.Contains(d.SQL, "FROM conversation_members") && t.armed.CompareAndSwap(true, false) {
		t.fired.Store(true)
		c, cancel := context.WithCancel(ctx)
		cancel()
		return c
	}
	return ctx
}
func (*expiryReadFault) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

var errFixtureExpiryPublish = errors.New("fixture publication interrupted")

// Durable publication is one Redis EVAL per recipient (stream + legacy signal).
type expiryPublishFault struct{ failAt, sent atomic.Int64 }

func (*expiryPublishFault) DialHook(next redis.DialHook) redis.DialHook { return next }
func (h *expiryPublishFault) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		if cmd.Name() != "eval" {
			return next(ctx, cmd)
		}
		if h.failAt.Load() > 0 && h.sent.Load() >= h.failAt.Load() {
			return errFixtureExpiryPublish
		}
		e := next(ctx, cmd)
		if e == nil {
			h.sent.Add(1)
		}
		return e
	}
}
func (h *expiryPublishFault) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		if len(cmds) == 0 || cmds[0].Name() != "eval" {
			return next(ctx, cmds)
		}
		if left := h.failAt.Load() - h.sent.Load(); h.failAt.Load() > 0 && left < int64(len(cmds)) {
			if left > 0 {
				if e := next(ctx, cmds[:int(left)]); e != nil {
					return e
				}
				h.sent.Add(left)
			}
			return errFixtureExpiryPublish
		}
		e := next(ctx, cmds)
		if e == nil {
			h.sent.Add(int64(len(cmds)))
		}
		return e
	}
}

func TestExpiryNotifyReadFailureIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable database required")
	}
	fault := &expiryReadFault{}
	cfg.ConnConfig.Tracer = fault
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	f := expiryNotifySetup(t, db, 3, false)
	s := &server{db: db, redis: rdb}
	fault.armed.Store(true)
	worked, e := s.notifyOneExpiredMessage(ctx)
	if !fault.fired.Load() {
		t.Fatal("recipient query was not interrupted")
	}
	if e == nil || worked {
		t.Fatalf("recipient query failure lost pending marker: worked=%v err=%v", worked, e)
	}
	f.marker(t, db, false)
	if worked, e = s.notifyOneExpiredMessage(ctx); e != nil || !worked {
		t.Fatalf("retry %v %v", worked, e)
	}
	f.marker(t, db, true)
	// The worker must not reserve a second database connection while it holds the marker lock.
	f.reset(t, db)
	singleCfg := cfg.Copy()
	singleCfg.MaxConns = 1
	single, e := pgxpool.NewWithConfig(ctx, singleCfg)
	if e != nil {
		t.Fatal(e)
	}
	defer single.Close()
	s.db = single
	short, stop := context.WithTimeout(ctx, 2*time.Second)
	defer stop()
	if worked, e = s.notifyOneExpiredMessage(short); e != nil || !worked {
		t.Fatalf("single connection %v %v", worked, e)
	}
	f.marker(t, db, true)

}

func TestExpiryNotifyReliableFanoutIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable database required")
	}
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	fault := &expiryPublishFault{}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	rdb.AddHook(fault)
	subClient := redis.NewClient(&redis.Options{Addr: addr})
	defer subClient.Close()
	s := &server{db: db, redis: rdb}
	for _, private := range []bool{false, true} {
		t.Run(fmt.Sprintf("private=%v", private), func(t *testing.T) {
			f := expiryNotifySetup(t, db, 270, private)
			// All members and an outsider subscribe; excluded users must see nothing.
			var channels []string
			for _, id := range f.users {
				channels = append(channels, authx.UserChannel(id))
			}
			sub := subClient.Subscribe(ctx, channels...)
			defer sub.Close()
			for range channels {
				if _, e := sub.Receive(ctx); e != nil {
					t.Fatal(e)
				}
			}
			read := func(n int, exact bool) {
				t.Helper()
				seen := map[string]bool{}
				wait, stop := context.WithTimeout(ctx, 3*time.Second)
				defer stop()
				// The worker publishes synchronously. The later marker on the
				// same Redis connection's subscriber bounds every earlier event.
				marker := "expiry-fixture-" + uuid.NewString()
				if count, e := subClient.Publish(wait, channels[0], marker).Result(); e != nil || count != 1 {
					t.Fatalf("sentinel subscribers=%d error=%v", count, e)
				}
				for {
					m, e := sub.ReceiveMessage(wait)
					if e != nil {
						t.Fatal("missing notification or sentinel", e)
					}
					if m.Channel == channels[0] && m.Payload == marker {
						break
					}
					var got realtimeEvent
					if !f.want[m.Channel] || seen[m.Channel] || json.Unmarshal([]byte(m.Payload), &got) != nil || got.Type != "message.expired" || got.MessageID != f.message || got.ConversationID != f.room || got.Message != nil {
						t.Fatalf("unexpected event channel=%s payload=%.200s", m.Channel, m.Payload)
					}
					seen[m.Channel] = true
				}
				if len(seen) != n || (exact && len(seen) != len(f.want)) {
					t.Fatalf("seen %d expected %d", len(seen), n)
				}
			}
			// Stop after some real publishes (cross a batch boundary when possible).
			fault.sent.Store(0)
			fault.failAt.Store(int64(min(129, len(f.want)-1)))
			if done, e := s.notifyOneExpiredMessage(ctx); !errors.Is(e, errFixtureExpiryPublish) || done {
				t.Fatalf("publish failure ignored: %v %v", done, e)
			}
			f.marker(t, db, false)
			read(int(fault.sent.Load()), false)
			fault.failAt.Store(0)
			start := make(chan struct{})
			results := make(chan struct {
				done bool
				err  error
			}, 2)
			for range 2 {
				go func() {
					<-start
					d, e := s.notifyOneExpiredMessage(ctx)
					results <- struct {
						done bool
						err  error
					}{d, e}
				}()
			}
			close(start)
			wins := 0
			for range 2 {
				r := <-results
				if r.err != nil {
					t.Fatal(r.err)
				}
				if r.done {
					wins++
				}
			}
			if wins != 1 {
				t.Fatalf("workers published %d times", wins)
			}
			f.marker(t, db, true)
			read(len(f.want), true)
			if d, e := s.notifyOneExpiredMessage(ctx); d || e != nil {
				t.Fatalf("completed marker repeated: %v %v", d, e)
			}
			read(0, false)
			// Failed database marker must not suppress a retry.
			f.reset(t, db)
			if _, e := db.Exec(ctx, `CREATE FUNCTION expiry_notify_fixture_reject() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture marker failure'; END; $$`); e != nil {
				t.Fatal(e)
			}
			t.Cleanup(func() {
				if _, e := db.Exec(context.Background(), "DROP FUNCTION expiry_notify_fixture_reject() CASCADE"); e != nil {
					t.Error(e)
				}
			})
			if _, e := db.Exec(ctx, fmt.Sprintf(`CREATE TRIGGER expiry_notify_fixture_reject BEFORE UPDATE ON messages FOR EACH ROW WHEN (OLD.id=%d AND NEW.expiry_notified_at IS NOT NULL) EXECUTE FUNCTION expiry_notify_fixture_reject()`, f.message)); e != nil {
				t.Fatal(e)
			}
			if d, e := s.notifyOneExpiredMessage(ctx); e == nil || d {
				t.Fatalf("marker error ignored %v %v", d, e)
			}
			f.marker(t, db, false)
			read(len(f.want), true)
			if _, e := db.Exec(ctx, "DROP TRIGGER expiry_notify_fixture_reject ON messages"); e != nil {
				t.Fatal(e)
			}
			if d, e := s.notifyOneExpiredMessage(ctx); e != nil || !d {
				t.Fatalf("marker retry %v %v", d, e)
			}
			f.marker(t, db, true)
			read(len(f.want), true)
			// A genuinely empty recipient set still commits the durable marker.
			f.reset(t, db)
			if private {
				if _, e := db.Exec(ctx, "UPDATE group_channels SET deleted_at=NOW() WHERE id=$1", f.channel); e != nil {
					t.Fatal(e)
				}
			} else {
				if _, e := db.Exec(ctx, "DELETE FROM conversation_members WHERE conversation_id=$1", f.room); e != nil {
					t.Fatal(e)
				}
			}
			if d, e := s.notifyOneExpiredMessage(ctx); !d || e != nil {
				t.Fatalf("empty recipients %v %v", d, e)
			}
			f.marker(t, db, true)
			read(0, false)
		})
	}
}

func BenchmarkExpiryNotify(b *testing.B) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		b.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		b.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		b.Fatal("disposable database required")
	}
	qt := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = qt
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		b.Fatal(e)
	}
	b.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		b.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	b.Cleanup(func() { rdb.Close() })
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	s := &server{db: db, redis: rdb}
	for _, n := range []int{1, 20, 100, 500} {
		for _, private := range []bool{false, true} {
			b.Run(fmt.Sprintf("%d/private=%v", n, private), func(b *testing.B) {
				f := expiryNotifySetup(b, db, n, private)
				lat := make([]int64, b.N)
				var queries, trips, commands int64
				b.ReportAllocs()
				b.ResetTimer()
				for i := range lat {
					b.StopTimer()
					f.reset(b, db)
					qt.queries.Store(0)
					rt.trips.Store(0)
					rt.commands.Store(0)
					b.StartTimer()
					start := time.Now()
					done, e := s.notifyOneExpiredMessage(ctx)
					lat[i] = time.Since(start).Nanoseconds()
					b.StopTimer()
					queries += qt.queries.Load()
					trips += rt.trips.Load()
					commands += rt.commands.Load()
					if e != nil || !done {
						b.Fatalf("worker %v %v", done, e)
					}
					f.marker(b, db, true)
					b.StartTimer()
				}
				b.StopTimer()
				slices.Sort(lat)
				b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
				b.ReportMetric(float64(trips)/float64(b.N), "redis-trips/op")
				b.ReportMetric(float64(commands)/float64(b.N), "redis-commands/op")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
				}
			})
		}
	}
}
