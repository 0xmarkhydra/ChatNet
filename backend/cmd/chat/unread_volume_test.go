package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type unreadVolumeFixture struct {
	ctx               context.Context
	db                *pgxpool.Pool
	rdb               *redis.Client
	handler           http.Handler
	token             string
	room, viewer      int64
	ids               []int64
	channels          []int64
	visible           map[int64]bool
	cursors           map[int64]int64
	lastRead, cleared int64
	blocked           map[int64]bool
	messages          []struct {
		id, channel, sender int64
		expired             bool
	}
}

func newUnreadVolumeFixture(t testing.TB, topics, volume int) *unreadVolumeFixture {
	t.Helper()
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable test_* or CI chatnet_it database required")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	f := &unreadVolumeFixture{ctx: ctx, db: db, rdb: rdb, visible: map[int64]bool{0: true}, cursors: map[int64]int64{}, blocked: map[int64]bool{}}
	t.Cleanup(func() {
		// Clear the synthetic message rows in one statement before deleting
		// the conversation; avoid row-by-row cascade work on large fixtures.
		if _, e := db.Exec(ctx, "DELETE FROM messages WHERE conversation_id=$1", f.room); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", f.room); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", f.ids); e != nil {
			t.Error(e)
		}
	})
	prefix := fmt.Sprintf("unreadvol_%d_", time.Now().UnixNano())
	f.ids = make([]int64, 5)
	for i := range f.ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,'!') RETURNING id", name+"@example.invalid", name).Scan(&f.ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	f.viewer = f.ids[1]
	f.token, err = authx.Sign("unread-volume-fixture", f.viewer, "fixture", "fixture", "fixture-unread-session")
	if err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','unread volume fixture',$1) RETURNING id", f.ids[0]).Scan(&f.room); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,id,CASE WHEN id=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) id", f.room, f.ids[0], f.ids)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", f.viewer, f.ids[2], f.ids[3])
	f.blocked[f.ids[2]], f.blocked[f.ids[3]] = true, true
	f.channels = append(f.channels, 0)
	for i := 1; i <= topics; i++ {
		private, deleted := i%2 == 1, i%7 == 0
		var channel int64
		if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private,deleted_at) VALUES($1,$2,$3,$4,CASE WHEN $5::boolean THEN NOW() ELSE NULL END) RETURNING id", f.room, fmt.Sprintf("fixture_%d", i), f.ids[0], private, deleted).Scan(&channel); err != nil {
			t.Fatal(err)
		}
		f.channels = append(f.channels, channel)
		selected := i%4 == 1
		if private && selected {
			exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", channel, f.room, f.viewer)
		}
		f.visible[channel] = !deleted && (!private || selected)
	}
	rows, err := db.Query(ctx, `
		INSERT INTO messages(conversation_id,channel_id,user_id,text,expires_at,deleted_at)
		SELECT $1,NULLIF(($2::bigint[])[g%cardinality($2::bigint[])+1],0),($3::bigint[])[g%5+1],'fixture',
		       CASE WHEN g%13=0 THEN NOW()-INTERVAL '1 hour' ELSE NULL END,
		       CASE WHEN g%17=0 THEN NOW() ELSE NULL END
		FROM generate_series(1,$4::int) g
		RETURNING id,COALESCE(channel_id,0),user_id,expires_at IS NOT NULL`, f.room, f.channels, f.ids, volume)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var m struct {
			id, channel, sender int64
			expired             bool
		}
		if err = rows.Scan(&m.id, &m.channel, &m.sender, &m.expired); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		f.messages = append(f.messages, m)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(f.messages) != volume {
		t.Fatal("fixture messages", err)
	}
	sort.Slice(f.messages, func(i, j int) bool { return f.messages[i].id < f.messages[j].id })
	if volume > 0 {
		f.lastRead = f.messages[volume/3].id
		f.cleared = f.messages[volume/7].id
		exec("UPDATE conversation_members SET last_read_message_id=$3,cleared_through_message_id=$4 WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer, f.lastRead, f.cleared)
		for i, channel := range f.channels {
			if i%3 == 0 {
				cursor := f.messages[volume/2].id
				if i%2 == 0 {
					cursor = 0
				}
				f.cursors[channel] = cursor
				exec("INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id) VALUES($1,$2,$3,$4)", f.room, f.viewer, channel, cursor)
			}
		}
	}
	s := &server{db: db, redis: rdb}
	f.handler = authx.Middleware("unread-volume-fixture", http.HandlerFunc(s.unreadSummary))
	return f
}

func (f *unreadVolumeFixture) expected() int64 {
	var n int64
	for _, m := range f.messages {
		read, ok := f.cursors[m.channel]
		if !ok {
			read = f.lastRead
		}
		if f.visible[m.channel] && !m.expired && m.id > max(read, f.cleared) && m.sender != f.viewer && !f.blocked[m.sender] {
			n++
		}
	}
	return n
}

func (f *unreadVolumeFixture) fetch() *httptest.ResponseRecorder {
	req := httptest.NewRequest("GET", "/api/conversations/unread", nil)
	req.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, req)
	return w
}

func (f *unreadVolumeFixture) check(t testing.TB, w *httptest.ResponseRecorder, want int64) {
	t.Helper()
	var got map[string]int64
	err := json.Unmarshal(w.Body.Bytes(), &got)
	count, exists := got["unreadCount"]
	if w.Code != 200 || err != nil || !exists || len(got) != 1 || count != want {
		t.Fatalf("unread status=%d got=%v want=%d", w.Code, got, want)
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("badge response is cacheable")
	}
}

func TestUnreadVolumeVisibilityIntegration(t *testing.T) {
	f := newUnreadVolumeFixture(t, 12, 300)
	initial := f.expected()
	if initial <= 0 {
		t.Fatal("fixture has no visible unread messages")
	}
	f.check(t, f.fetch(), initial)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	// Revocation and unblock must immediately change the badge model.
	ch := f.channels[1]
	exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", ch, f.viewer)
	f.visible[ch] = false
	revoked := f.expected()
	if revoked >= initial {
		t.Fatal("fixture did not exercise private channel revocation")
	}
	f.check(t, f.fetch(), revoked)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", f.viewer, f.ids[2])
	delete(f.blocked, f.ids[2])
	unblocked := f.expected()
	if unblocked <= revoked {
		t.Fatal("fixture did not exercise unblock")
	}
	f.check(t, f.fetch(), unblocked)
	exec("UPDATE group_channels SET deleted_at=NOW() WHERE id=$1", f.channels[2])
	f.visible[f.channels[2]] = false
	deleted := f.expected()
	if deleted >= unblocked {
		t.Fatal("fixture did not exercise channel deletion")
	}
	f.check(t, f.fetch(), deleted)
	exec("INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2)", f.room, f.viewer)
	f.check(t, f.fetch(), 0)
	exec("DELETE FROM conversation_archives WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer)
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", f.room, f.viewer)
	f.check(t, f.fetch(), 0)
	k := chatLockSessionKey(f.viewer, "fixture-unread-session")
	if err := f.rdb.Set(f.ctx, k, "1", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	defer f.rdb.Del(f.ctx, k)
	f.check(t, f.fetch(), f.expected())
}

func BenchmarkUnreadVolume(b *testing.B) {
	for _, tc := range []struct{ topics, messages int }{{0, 0}, {0, 20}, {30, 10000}} {
		b.Run(fmt.Sprintf("topics%d_messages%d", tc.topics, tc.messages), func(b *testing.B) {
			f := newUnreadVolumeFixture(b, tc.topics, tc.messages)
			want := f.expected()
			f.check(b, f.fetch(), want)
			lat := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				start := time.Now()
				w := f.fetch()
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				f.check(b, w, want)
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
