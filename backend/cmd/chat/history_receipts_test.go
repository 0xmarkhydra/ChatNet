package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type receiptHistoryFixture struct {
	db                *pgxpool.Pool
	ctx               context.Context
	handler           http.Handler
	token             string
	room, channel     int64
	viewer            int64
	ids, messages     []int64
	selected, blocked map[int64]bool
	cursor            map[int64]int64
	senders           map[int64]int64
}

func newReceiptHistoryFixture(t testing.TB, memberCount, messageCount int, private bool) *receiptHistoryFixture {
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
	f := &receiptHistoryFixture{db: db, ctx: ctx, selected: map[int64]bool{}, blocked: map[int64]bool{}, cursor: map[int64]int64{}, senders: map[int64]int64{}}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", f.room); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", f.ids); e != nil {
			t.Error(e)
		}
	})
	prefix := fmt.Sprintf("receipt_fixture_%d_", time.Now().UnixNano())
	rows, err := db.Query(ctx, "INSERT INTO users(email,username,password_hash,display_name) SELECT $1||g||'@example.invalid',$1||g,'!',$1||g FROM generate_series(1,$2::int) g RETURNING id", prefix, memberCount)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		f.ids = append(f.ids, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(f.ids) != memberCount {
		t.Fatal("seed users", err)
	}
	slices.Sort(f.ids)
	f.viewer = f.ids[1]
	f.token, err = authx.Sign("receipt-fixture", f.viewer, "fixture", "fixture")
	if err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','receipt fixture',$1) RETURNING id", f.ids[0]).Scan(&f.room); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,id,CASE WHEN id=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) id", f.room, f.ids[0], f.ids); err != nil {
		t.Fatal(err)
	}
	var channel any
	if private {
		if err = db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'private fixture',$2,true) RETURNING id", f.room, f.ids[0]).Scan(&f.channel); err != nil {
			t.Fatal(err)
		}
		channel = f.channel
		for i, id := range f.ids {
			if i == 1 || i == 3 || i > 0 && i%2 == 0 {
				f.selected[id] = true
				if _, err = db.Exec(ctx, "INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", f.channel, f.room, id); err != nil {
					t.Fatal(err)
				}
			}
		}
	}
	if memberCount >= 4 {
		if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", f.viewer, f.ids[2], f.ids[3]); err != nil {
			t.Fatal(err)
		}
		f.blocked[f.ids[2]] = true
		f.blocked[f.ids[3]] = true
	}
	secondSender := f.ids[1]
	if memberCount >= 6 {
		secondSender = f.ids[4]
	}
	rows, err = db.Query(ctx, "INSERT INTO messages(conversation_id,channel_id,user_id,text) SELECT $1,$2,CASE WHEN g%2=0 THEN $3::bigint ELSE $4::bigint END,'receipt fixture' FROM generate_series(1,$5::int) g RETURNING id,user_id", f.room, channel, f.ids[0], secondSender, messageCount)
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var id, sender int64
		if err = rows.Scan(&id, &sender); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		f.messages = append(f.messages, id)
		f.senders[id] = sender
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(f.messages) != messageCount {
		t.Fatal("seed messages", err)
	}
	slices.Sort(f.messages)
	cursors := make([]int64, len(f.ids))
	for i, id := range f.ids {
		switch i % 3 {
		case 0:
			cursors[i] = f.messages[len(f.messages)-1]
		case 1:
			cursors[i] = f.messages[len(f.messages)/2]
		case 2:
			cursors[i] = f.messages[len(f.messages)-1]
		}
		f.cursor[id] = cursors[i]
	}
	if _, err = db.Exec(ctx, "UPDATE conversation_members cm SET last_read_message_id=t.cursor FROM unnest($2::bigint[],$3::bigint[]) t(id,cursor) WHERE cm.conversation_id=$1 AND cm.user_id=t.id", f.room, f.ids, cursors); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	f.handler = authx.Middleware("receipt-fixture", http.HandlerFunc(s.listMessages))
	return f
}

func (f *receiptHistoryFixture) fetch(limit int) *httptest.ResponseRecorder {
	req := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations/%d/messages?channelId=%d&limit=%d", f.room, f.channel, limit), nil)
	req.SetPathValue("id", fmt.Sprint(f.room))
	req.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, req)
	return w
}
func (f *receiptHistoryFixture) check(t testing.TB, w *httptest.ResponseRecorder, limit int) {
	t.Helper()
	var got []message
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got) != limit {
		t.Fatalf("history status=%d count=%d expected=%d", w.Code, len(got), limit)
	}
	expectedIDs := f.messages[len(f.messages)-limit:]
	for i, msg := range got {
		if msg.ID != expectedIDs[i] || msg.SenderID != f.senders[msg.ID] {
			t.Fatal("history order or sender")
		}
		want := []int64{}
		for _, id := range f.ids {
			if id != msg.SenderID && f.cursor[id] >= msg.ID && !f.blocked[id] && (f.channel == 0 || id == f.ids[0] || f.selected[id]) {
				want = append(want, id)
			}
		}
		if !slices.Equal(msg.ReadByUserIDs, want) {
			t.Fatalf("receipt mismatch message index=%d got=%v want=%v", i, msg.ReadByUserIDs, want)
		}
	}
}

func TestHistoryReceiptVisibilityIntegration(t *testing.T) {
	for _, private := range []bool{false, true} {
		t.Run(fmt.Sprintf("private=%t", private), func(t *testing.T) {
			f := newReceiptHistoryFixture(t, 8, 10, private)
			f.check(t, f.fetch(10), 10)
			f.check(t, f.fetch(1), 1)
			if private {
				id := f.ids[6]
				if _, err := f.db.Exec(f.ctx, "DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", f.channel, id); err != nil {
					t.Fatal(err)
				}
				delete(f.selected, id)
				f.check(t, f.fetch(10), 10)
				if _, err := f.db.Exec(f.ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", f.viewer, f.ids[2]); err != nil {
					t.Fatal(err)
				}
				delete(f.blocked, f.ids[2])
				f.check(t, f.fetch(10), 10)
				if _, err := f.db.Exec(f.ctx, "DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", f.channel, f.viewer); err != nil {
					t.Fatal(err)
				}
				if w := f.fetch(10); w.Code != 404 {
					t.Fatalf("revoked viewer status %d", w.Code)
				}
				if _, err := f.db.Exec(f.ctx, "INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", f.channel, f.room, f.viewer); err != nil {
					t.Fatal(err)
				}
				f.check(t, f.fetch(10), 10)
				if _, err := f.db.Exec(f.ctx, "UPDATE group_channels SET deleted_at=NOW() WHERE id=$1", f.channel); err != nil {
					t.Fatal(err)
				}
				if w := f.fetch(10); w.Code != 404 {
					t.Fatalf("removed channel status %d", w.Code)
				}
			}
		})
	}
}

func BenchmarkHistoryReceipts(b *testing.B) {
	for _, tc := range []struct {
		members, messages int
		private           bool
	}{
		{2, 20, false}, {50, 200, false}, {200, 200, true}, {200, 200, false},
	} {
		name := fmt.Sprintf("members%d_messages%d_private%t", tc.members, tc.messages, tc.private)
		b.Run(name, func(b *testing.B) {
			f := newReceiptHistoryFixture(b, tc.members, tc.messages, tc.private)
			f.check(b, f.fetch(tc.messages), tc.messages)
			lat := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				start := time.Now()
				w := f.fetch(tc.messages)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				f.check(b, w, tc.messages)
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}

func TestFirstUnreadHistoryBoundaryIntegration(t *testing.T) {
	for _, private := range []bool{false, true} {
		t.Run(fmt.Sprintf("private=%t", private), func(t *testing.T) {
			f := newReceiptHistoryFixture(t, 8, 10, private)
			exec := func(q string, args ...any) {
				t.Helper()
				if _, e := f.db.Exec(f.ctx, q, args...); e != nil {
					t.Fatal(e)
				}
			}
			ids := f.messages
			exec(`UPDATE conversation_members SET last_read_message_id=0,cleared_through_message_id=$3 WHERE conversation_id=$1 AND user_id=$2`, f.room, f.viewer, ids[0])
			exec(`UPDATE messages SET expires_at=now()-interval '1 day' WHERE id=$1`, ids[1])
			exec(`UPDATE messages SET user_id=$2 WHERE id=$1`, ids[2], f.viewer)
			exec(`UPDATE messages SET user_id=$2 WHERE id=$1`, ids[3], f.ids[2])
			exec(`UPDATE messages SET user_id=$2 WHERE id=$1`, ids[4], f.ids[3])
			// Recall does not erase the unread boundary in the existing contract.
			exec(`UPDATE messages SET deleted_at=now() WHERE id=$1`, ids[5])
			var channel any
			if private {
				channel = f.channel
			}
			var tail int64
			if e := f.db.QueryRow(f.ctx, `INSERT INTO messages(conversation_id,channel_id,user_id,text) VALUES($1,$2,$3,'unread tail') RETURNING id`, f.room, channel, f.ids[0]).Scan(&tail); e != nil {
				t.Fatal(e)
			}
			request := func(room, ch int64, query string, status int) []message {
				t.Helper()
				r := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations/%d/messages?channelId=%d%s", room, ch, query), nil)
				r.SetPathValue("id", fmt.Sprint(room))
				r.Header.Set("Authorization", "Bearer "+f.token)
				w := httptest.NewRecorder()
				f.handler.ServeHTTP(w, r)
				if w.Code != status {
					t.Fatalf("status %d want %d: %s", w.Code, status, w.Body.String())
				}
				if status != 200 {
					return nil
				}
				var items []message
				if e := json.Unmarshal(w.Body.Bytes(), &items); e != nil {
					t.Fatal(e)
				}
				return items
			}
			check := func(room, ch int64, query string, want int64) {
				t.Helper()
				got := request(room, ch, query, 200)
				if len(got) == 0 {
					t.Fatal("missing history")
				}
				for _, m := range got {
					if m.FirstUnreadMessageID == nil || *m.FirstUnreadMessageID != want {
						t.Fatalf("id=%d boundary=%v want=%d", m.ID, m.FirstUnreadMessageID, want)
					}
				}
			}
			check(f.room, f.channel, "", ids[5])
			check(f.room, f.channel, "&search=receipt%20fixture&limit=1", ids[5])
			check(f.room, f.channel, fmt.Sprintf("&before=%d", ids[8]), ids[5])
			cursor := func(id int64) {
				t.Helper()
				exec(`INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id) VALUES($1,$2,$3,$4) ON CONFLICT(conversation_id,user_id,channel_id) DO UPDATE SET last_read_message_id=EXCLUDED.last_read_message_id`, f.room, f.viewer, f.channel, id)
			}
			cursor(ids[9])
			check(f.room, f.channel, "", tail)
			cursor(tail)
			check(f.room, f.channel, "", 0)
			exec(`UPDATE conversation_members SET last_read_message_id=$3 WHERE conversation_id=$1 AND user_id=$2`, f.room, f.viewer, tail)
			cursor(0)
			check(f.room, f.channel, "&search=receipt%20fixture", ids[5])
			if private {
				exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", f.channel, f.viewer)
				request(f.room, f.channel, "", 404)
				request(f.room, f.channel, "&search=receipt%20fixture", 404)
			}
			// Direct history remains readable after a block, but the blocked peer never counts as unread.
			var direct, peerMessage int64
			if e := f.db.QueryRow(f.ctx, `INSERT INTO conversations(type,created_by) VALUES('direct',$1) RETURNING id`, f.viewer).Scan(&direct); e != nil {
				t.Fatal(e)
			}
			t.Cleanup(func() {
				if _, e := f.db.Exec(f.ctx, "DELETE FROM conversations WHERE id=$1", direct); e != nil {
					t.Error(e)
				}
			})
			exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", direct, f.viewer, f.ids[2])
			if e := f.db.QueryRow(f.ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'direct boundary') RETURNING id`, direct, f.ids[2]).Scan(&peerMessage); e != nil {
				t.Fatal(e)
			}
			exec("INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'own direct boundary')", direct, f.viewer)
			check(direct, 0, "", 0)
			check(direct, 0, "&search=direct", 0)
			exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", f.viewer, f.ids[2])
			check(direct, 0, "", peerMessage)
			check(direct, 0, "&search=direct", peerMessage)
		})
	}
}
