package main

import (
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestCallLeaveEndRolesIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var tokens [4]string
	var rooms []int64
	t.Cleanup(func() {
		c, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if _, e := db.Exec(c, "DELETE FROM call_revocations WHERE conversation_id=ANY($1::bigint[])", rooms); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(c, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", rooms); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(c, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids[:]); e != nil {
			t.Error(e)
		}
	})
	prefix := fmt.Sprintf("call_lifecycle_http_%d_", time.Now().UnixNano())
	for i := range ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("fixture-only", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	seed := func(kind string, participants []int64) (string, int64) {
		t.Helper()
		var room int64
		if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,'fixture',$2) RETURNING id", kind, ids[0]).Scan(&room); err != nil {
			t.Fatal(err)
		}
		rooms = append(rooms, room)
		for i, id := range participants {
			role := "member"
			if i == 0 {
				role = "owner"
			} else if kind == "group" && i == 1 {
				role = "admin"
			}
			exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, id, role)
		}
		callID, err := secureID("call_", 16)
		if err != nil {
			t.Fatal(err)
		}
		liveRoom, err := secureID("cn_", 16)
		if err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,started_at) VALUES($1,$2,$3,'audio','active',$4,NOW())", callID, room, ids[0], liveRoom)
		for i, id := range participants {
			role := "participant"
			if i == 0 {
				role = "host"
			} else if kind == "group" && i == 1 {
				role = "cohost"
			}
			exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,$3,NOW())", callID, id, role)
		}
		return callID, room
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("POST /api/calls/{id}/leave", authx.Middleware("fixture-only", http.HandlerFunc(s.leaveCall)))
	mux.Handle("POST /api/calls/{id}/end", authx.Middleware("fixture-only", http.HandlerFunc(s.endCall)))
	call := func(actor int, id, action string, want int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest("POST", "/api/calls/"+id+"/"+action, nil).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != want {
			t.Fatalf("%s actor=%d got=%d want=%d: %s", action, actor, rec.Code, want, rec.Body.String())
		}
		return rec
	}
	state := func(id string, wantStatus string, wantLeft, wantFinishJobs, wantLeaveJobs int) *time.Time {
		t.Helper()
		var status string
		var ended *time.Time
		var left, finished, leaves int
		if err := db.QueryRow(ctx, "SELECT status,ended_at FROM call_sessions WHERE id=$1", id).Scan(&status, &ended); err != nil {
			t.Fatal(err)
		}
		if err := db.QueryRow(ctx, "SELECT count(*) FROM call_participants WHERE call_id=$1 AND left_at IS NOT NULL", id).Scan(&left); err != nil {
			t.Fatal(err)
		}
		if err := db.QueryRow(ctx, "SELECT count(*) FILTER(WHERE reason='call_finished'),count(*) FILTER(WHERE reason='participant_left') FROM call_revocations WHERE call_id=$1", id).Scan(&finished, &leaves); err != nil {
			t.Fatal(err)
		}
		if status != wantStatus || left != wantLeft || finished != wantFinishJobs || leaves != wantLeaveJobs {
			t.Fatalf("state %s left=%d finishJobs=%d leaveJobs=%d", status, left, finished, leaves)
		}
		return ended
	}
	group, _ := seed("group", ids[:3])
	call(3, group, "leave", 404)
	call(3, group, "end", 404)
	call(2, group, "end", 403)
	state(group, "active", 0, 0, 0)
	call(2, group, "leave", 200)
	state(group, "active", 1, 0, 1)
	var left time.Time
	if err = db.QueryRow(ctx, "SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2", group, ids[2]).Scan(&left); err != nil {
		t.Fatal(err)
	}
	call(2, group, "leave", 200)
	state(group, "active", 1, 0, 1)
	var repeated time.Time
	if err = db.QueryRow(ctx, "SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2", group, ids[2]).Scan(&repeated); err != nil || !left.Equal(repeated) {
		t.Fatal("repeat leave changed original timestamp", err)
	}
	ended := call(1, group, "end", 200)
	var view callSession
	if json.Unmarshal(ended.Body.Bytes(), &view) != nil || view.Status != "ended" || view.EndedAt == nil {
		t.Fatal("end response did not reflect ended call")
	}
	endedAt := state(group, "ended", 3, 1, 1)
	if endedAt == nil {
		t.Fatal("missing ended timestamp")
	}
	call(0, group, "end", 200)
	same := state(group, "ended", 3, 1, 1)
	if same == nil || !endedAt.Equal(*same) {
		t.Fatal("repeat end changed original timestamp")
	}
	if err = db.QueryRow(ctx, "SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2", group, ids[2]).Scan(&repeated); err != nil || !left.Equal(repeated) {
		t.Fatal("end changed previously departed timestamp")
	}
	direct, _ := seed("direct", []int64{ids[0], ids[2]})
	call(2, direct, "leave", 200)
	state(direct, "ended", 2, 1, 0)
	call(0, direct, "end", 200)
	state(direct, "ended", 2, 1, 0)
	call(0, "invalid-call", "leave", 404)
	call(0, "invalid-call", "end", 404)
}

// Synchronize the two active-state reads at their first status update so the
// race is deterministic rather than relying on request scheduling or sleeps.
type callFinishBarrierTrace struct {
	armed   atomic.Bool
	arrived atomic.Int32
	gate    chan struct{}
}

func (t *callFinishBarrierTrace) TraceQueryStart(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	if t.armed.Load() && strings.Contains(d.SQL, "UPDATE call_sessions") && strings.Contains(d.SQL, "ended_at") {
		if t.arrived.Add(1) == 2 {
			close(t.gate)
		}
		select {
		case <-t.gate:
		case <-ctx.Done():
		}
	}
	return ctx
}
func (*callFinishBarrierTrace) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func TestConcurrentCallEndIsIdempotentIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	cfg.MaxConns = 4
	barrier := &callFinishBarrierTrace{gate: make(chan struct{})}
	cfg.ConnConfig.Tracer = barrier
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
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var tokens [2]string
	var room int64
	prefix := fmt.Sprintf("call_finish_race_%d_", time.Now().UnixNano())
	t.Cleanup(func() {
		c, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if _, e := db.Exec(c, "DELETE FROM call_revocations WHERE conversation_id=$1", room); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(c, "DELETE FROM conversations WHERE id=$1", room); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(c, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids[:]); e != nil {
			t.Error(e)
		}
	})
	for i := range ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("fixture-only", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'admin')", room, ids[0], ids[1])
	callID, err := secureID("call_", 16)
	if err != nil {
		t.Fatal(err)
	}
	liveRoom, err := secureID("cn_", 16)
	if err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,started_at) VALUES($1,$2,$3,'audio','active',$4,NOW())", callID, room, ids[0], liveRoom)
	exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'cohost',NOW())", callID, ids[0], ids[1])
	sub := rdb.Subscribe(ctx, authx.UserChannel(ids[0]))
	defer sub.Close()
	if _, err := sub.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	events := sub.Channel()
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("POST /api/calls/{id}/end", authx.Middleware("fixture-only", http.HandlerFunc(s.endCall)))
	responses := make(chan *httptest.ResponseRecorder, 2)
	barrier.armed.Store(true)
	for _, token := range tokens {
		go func(token string) {
			req := httptest.NewRequest("POST", "/api/calls/"+callID+"/end", nil).WithContext(ctx)
			req.Header.Set("Authorization", "Bearer "+token)
			rec := httptest.NewRecorder()
			mux.ServeHTTP(rec, req)
			responses <- rec
		}(token)
	}
	var ended [2]*time.Time
	for i := range ended {
		select {
		case rec := <-responses:
			var call callSession
			if rec.Code != 200 || json.Unmarshal(rec.Body.Bytes(), &call) != nil || call.Status != "ended" || call.EndedAt == nil {
				t.Fatalf("finish status %d %s", rec.Code, rec.Body.String())
			}
			ended[i] = call.EndedAt
		case <-ctx.Done():
			t.Fatal("finish barrier did not resolve", ctx.Err())
		}
	}
	barrier.armed.Store(false)
	if barrier.arrived.Load() != 2 {
		t.Fatal("did not exercise two concurrent finish transactions")
	}
	var persisted time.Time
	var jobs, left int
	if err = db.QueryRow(ctx, "SELECT ended_at,(SELECT count(*) FROM call_revocations WHERE call_id=$1 AND reason='call_finished'),(SELECT count(*) FROM call_participants WHERE call_id=$1 AND left_at IS NOT NULL) FROM call_sessions WHERE id=$1", callID).Scan(&persisted, &jobs, &left); err != nil {
		t.Fatal(err)
	}
	if jobs != 1 || left != 2 {
		t.Fatal("finish state", jobs, left)
	}
	if !ended[0].Equal(persisted) || !ended[1].Equal(persisted) {
		t.Error("concurrent end returned different timestamps from the persisted end")
	}
	select {
	case m := <-events:
		var e callEvent
		if m == nil || json.Unmarshal([]byte(m.Payload), &e) != nil || e.Type != "call.ended" || e.CallID != callID {
			t.Fatal("missing call ended event")
		}
	case <-ctx.Done():
		t.Fatal("missing call ended event")
	}
	select {
	case <-events:
		t.Fatal("duplicate call ended event")
	case <-time.After(150 * time.Millisecond):
	}
}
