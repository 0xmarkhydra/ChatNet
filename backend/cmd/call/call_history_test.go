package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestCallHistoryFiltersIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var users [4]int64
	var names [4]string
	for i := range users {
		names[i] = fmt.Sprintf("history_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
	}
	viewer := users[0]
	const secret = "call-history-fixture"
	sid := uuid.NewString()
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[0]+"-fixture", viewer, sid)
	token, e := authx.Sign(secret, viewer, names[0], names[0], sid)
	if e != nil {
		t.Fatal(e)
	}
	secondSID := uuid.NewString()
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[0]+"-second-fixture", viewer, secondSID)
	secondToken, e := authx.Sign(secret, viewer, names[0], names[0], secondSID)
	if e != nil {
		t.Fatal(e)
	}
	defer func() {
		var keys []string
		for _, session := range []string{sid, secondSID} {
			keys = append(keys, fmt.Sprintf("chatnet:auth:session:active:%d:%s", viewer, session), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", viewer, session))
		}
		if err := rdb.Del(context.Background(), keys...).Err(); err != nil {
			t.Error(err)
		}
	}()
	var rooms []int64
	defer func() { db.Exec(context.Background(), "DELETE FROM conversations WHERE id=ANY($1)", rooms) }()
	room := func(kind string, members ...int64) int64 {
		t.Helper()
		var id int64
		if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,'history fixture',$2) RETURNING id", kind, members[0]).Scan(&id); e != nil {
			t.Fatal(e)
		}
		rooms = append(rooms, id)
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,uid,CASE WHEN uid=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) uid", id, members[0], members)
		return id
	}
	direct := room("direct", viewer, users[1])
	group := room("group", users[1], viewer, users[2])
	stale := room("group", users[2], users[3])
	blocked := room("direct", viewer, users[3])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[3], viewer)
	stamp := time.Now().UTC().Truncate(time.Microsecond)
	prefix := fmt.Sprintf("history-%d-", stamp.UnixMicro())
	call := func(suffix string, conversation, caller int64, date time.Time, status string, joined, declined bool) string {
		t.Helper()
		id := prefix + suffix
		var started, ended, join, decline *time.Time
		stop := date.Add(3 * time.Minute)
		ended = &stop
		if status == "ended" {
			start := date.Add(time.Minute)
			started = &start
		}
		if joined {
			join = started
		}
		if declined {
			decline = &stop
		}
		exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at) VALUES($1,$2,$3,'audio',$4,$1,$5,$6,$7)", id, conversation, caller, status, date, started, ended)
		exec("INSERT INTO call_participants(call_id,user_id,role,invited_at,joined_at,declined_at) VALUES($1,$2,'participant',$3,$4,$5)", id, viewer, date, join, decline)
		if caller != viewer {
			exec("INSERT INTO call_participants(call_id,user_id,role,invited_at,joined_at) VALUES($1,$2,'host',$3,$3)", id, caller, date)
		}
		return id
	}
	directMissed := call("003", direct, users[1], stamp, "cancelled", false, false)
	declined := call("002", direct, users[1], stamp, "cancelled", false, true)
	joined := call("001", direct, users[1], stamp.Add(-time.Second), "ended", true, false)
	outgoing := call("000", direct, viewer, stamp.Add(-2*time.Second), "cancelled", false, false)
	groupMissed := call("004", group, users[1], stamp, "ended", false, false)
	call("hidden1", stale, users[2], stamp, "ended", false, false)
	call("hidden2", blocked, users[3], stamp, "cancelled", false, false)
	// Populate old history with 2,000 finished joined calls. This checks the old 100 limit
	// and gives the planner a reproducible synthetic history for comparison.
	exec(`INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at)
 SELECT $1||i,$2,$3,'audio','ended',$1||i,$4::timestamptz-i*INTERVAL '1 minute',$4::timestamptz-i*INTERVAL '1 minute',$4::timestamptz-i*INTERVAL '1 minute'+INTERVAL '20 seconds' FROM generate_series(1,2000)i`, prefix+"old-", direct, viewer, stamp.Add(-time.Hour))
	exec(`INSERT INTO call_participants(call_id,user_id,role,invited_at,joined_at)
 SELECT id,$1,'host',created_at,started_at FROM call_sessions WHERE conversation_id=$2 AND id LIKE $3`, viewer, direct, prefix+"old-%")
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	h := authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.callHistory))
	req := func(q string, status int, device ...string) []byte {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/calls/history"+q, nil).WithContext(ctx)
		selected := token
		if len(device) > 0 {
			selected = device[0]
		}
		r.Header.Set("Authorization", "Bearer "+selected)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s got %d want %d: %s", q, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	var legacy []map[string]json.RawMessage
	if e = json.Unmarshal(req("", 200), &legacy); e != nil || len(legacy) != 100 || legacy[0]["durationSeconds"] != nil || legacy[0]["missed"] != nil {
		t.Fatal("legacy history", len(legacy), e)
	}
	type entry struct {
		ID                                string
		MediaType, Status                 string
		ConversationID                    int64
		CreatedAt                         time.Time
		Joined, Declined, Missed, IsGroup bool
		DurationSeconds, ParticipantCount int64
	}
	type page struct {
		Calls        []entry
		MissedCount  int64
		NextBefore   *time.Time
		NextBeforeID *string
	}
	list := func(q string, device ...string) page {
		t.Helper()
		var v page
		if e = json.Unmarshal(req(q, 200, device...), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	q := fmt.Sprintf("?conversationId=%d&limit=2", direct)
	first := list(q)
	if len(first.Calls) != 2 || first.Calls[0].ID != directMissed || !first.Calls[0].Missed || first.Calls[1].ID != declined || !first.Calls[1].Declined || first.Calls[1].Missed || first.MissedCount != 1 || first.NextBefore == nil || first.NextBeforeID == nil {
		t.Fatal(first)
	}
	newMissed := call("005", direct, users[1], stamp.Add(time.Second), "cancelled", false, false)
	second := list(q + "&before=" + url.QueryEscape(first.NextBefore.Format(time.RFC3339Nano)) + "&beforeId=" + url.QueryEscape(*first.NextBeforeID))
	if len(second.Calls) != 2 || second.Calls[0].ID != joined || !second.Calls[0].Joined || second.Calls[0].DurationSeconds != 120 || second.Calls[1].ID != outgoing || second.Calls[1].Missed || second.MissedCount != 2 {
		t.Fatal(second)
	}
	misses := list(fmt.Sprintf("?conversationId=%d&missed=true", direct))
	if len(misses.Calls) != 2 || misses.MissedCount != 2 || misses.Calls[1].ID != directMissed {
		t.Fatal(misses)
	}
	g := list(fmt.Sprintf("?conversationId=%d&missed=true", group))
	if len(g.Calls) != 1 || g.Calls[0].ID != groupMissed || !g.Calls[0].IsGroup || g.Calls[0].ParticipantCount != 1 || g.Calls[0].DurationSeconds != 0 || g.MissedCount != 1 {
		t.Fatal(g)
	}
	for _, id := range []int64{stale, blocked} {
		v := list(fmt.Sprintf("?conversationId=%d", id))
		if len(v.Calls) != 0 || v.MissedCount != 0 {
			t.Fatal("permission leak", v)
		}
	}
	allMisses := list("?missed=true")
	if allMisses.MissedCount != 3 || len(allMisses.Calls) != 3 {
		t.Fatal(allMisses)
	}
	for _, bad := range []string{"?conversationId=0", "?missed=maybe", "?limit=101", "?before=bad&beforeId=x", "?beforeId=x"} {
		req(bad, 400)
	}
	t.Run("complete_history_across_devices", func(t *testing.T) {
		var beforeCount int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM call_sessions WHERE conversation_id=$1", direct).Scan(&beforeCount); err != nil || beforeCount != 2005 {
			t.Fatal("history fixture count", beforeCount, err)
		}
		expected := []string{newMissed, directMissed, declined, joined, outgoing}
		for i := 1; i <= 2000; i++ {
			expected = append(expected, fmt.Sprintf("%sold-%d", prefix, i))
		}
		base := fmt.Sprintf("?conversationId=%d&limit=100", direct)
		cursor := ""
		for offset := 0; offset < len(expected); offset += 100 {
			device := []string{token, secondToken}[(offset/100)%2]
			p := list(base+cursor, device)
			end := min(offset+100, len(expected))
			if len(p.Calls) != end-offset || p.MissedCount != 2 {
				t.Fatal("page size or global missed count changed", offset, len(p.Calls), p.MissedCount)
			}
			for i, c := range p.Calls {
				index := offset + i
				if c.ID != expected[index] || c.ConversationID != direct || c.IsGroup {
					t.Fatal("wrong history identity/order", index, c.ID)
				}
				if index >= 5 && (!c.Joined || c.Declined || c.Missed || c.DurationSeconds != 20 || c.ParticipantCount != 1 || !c.CreatedAt.Equal(stamp.Add(-time.Hour-time.Duration(index-4)*time.Minute))) {
					t.Fatal("old call metadata changed", index)
				}
			}
			last := p.Calls[len(p.Calls)-1]
			cursor = "&before=" + url.QueryEscape(last.CreatedAt.Format(time.RFC3339Nano)) + "&beforeId=" + url.QueryEscape(last.ID)
			if end == len(expected) {
				if p.NextBefore != nil || p.NextBeforeID != nil {
					t.Fatal("terminal cursor")
				}
			} else if p.NextBefore == nil || p.NextBeforeID == nil || !p.NextBefore.Equal(last.CreatedAt) || *p.NextBeforeID != last.ID {
				t.Fatal("cursor differs from last returned call")
			}
		}
		if empty := list(base+cursor, secondToken); len(empty.Calls) != 0 || empty.NextBefore != nil || empty.NextBeforeID != nil || empty.MissedCount != 2 {
			t.Fatal("history cursor did not terminate")
		}
		var afterCount int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM call_sessions WHERE conversation_id=$1", direct).Scan(&afterCount); err != nil || afterCount != beforeCount {
			t.Fatal("history read changed stored calls", afterCount, err)
		}
	})
	t.Run("group_audio_video_history_metadata", func(t *testing.T) {
		video := call("group-video", group, users[1], stamp.Add(3*time.Second), "ended", true, false)
		audio := call("group-audio", group, viewer, stamp.Add(2*time.Second), "ended", true, false)
		videoDeclined := call("group-declined", group, users[1], stamp.Add(time.Second), "cancelled", false, true)
		exec("UPDATE call_sessions SET media_type='video',ended_at=started_at+INTERVAL '12.9 seconds' WHERE id=$1", video)
		exec("UPDATE call_sessions SET media_type='video' WHERE id=$1", videoDeclined)
		// The group video had three actual participants. The audio fixture has
		// an invited participant who never joined and must not add to the count.
		exec("INSERT INTO call_participants(call_id,user_id,role,invited_at,joined_at) VALUES($1,$2,'participant',$3,$3),($4,$2,'participant',$3,NULL)", video, users[2], stamp, audio)
		query := fmt.Sprintf("?conversationId=%d&limit=10", group)
		a, b := list(query, token), list(query, secondToken)
		if !reflect.DeepEqual(a, b) || len(a.Calls) != 4 || a.MissedCount != 1 || a.NextBefore != nil || a.NextBeforeID != nil {
			t.Fatal("group history differs between devices or has wrong counts", a)
		}
		want := []entry{
			{ID: video, MediaType: "video", Status: "ended", ConversationID: group, CreatedAt: stamp.Add(3 * time.Second), Joined: true, IsGroup: true, DurationSeconds: 12, ParticipantCount: 3},
			{ID: audio, MediaType: "audio", Status: "ended", ConversationID: group, CreatedAt: stamp.Add(2 * time.Second), Joined: true, IsGroup: true, DurationSeconds: 120, ParticipantCount: 1},
			{ID: videoDeclined, MediaType: "video", Status: "cancelled", ConversationID: group, CreatedAt: stamp.Add(time.Second), Declined: true, IsGroup: true, ParticipantCount: 1},
			{ID: groupMissed, MediaType: "audio", Status: "ended", ConversationID: group, CreatedAt: stamp, Missed: true, IsGroup: true, ParticipantCount: 1},
		}
		for i, got := range a.Calls {
			if !got.CreatedAt.Equal(want[i].CreatedAt) {
				t.Fatal("call date changed", i)
			}
			got.CreatedAt = time.Time{}
			want[i].CreatedAt = time.Time{}
			if got != want[i] {
				t.Fatalf("group entry %d got %+v want %+v", i, got, want[i])
			}
		}
		missed := list(query+"&missed=true", secondToken)
		if len(missed.Calls) != 1 || missed.Calls[0].ID != groupMissed || missed.MissedCount != 1 {
			t.Fatal("joined or declined video counted as missed")
		}
	})
	// Actual plan at an isolated scale. Existing participant/user and conversation/time
	// indexes are available; record whether the planner needs expensive sorting.
	exec("ANALYZE call_sessions")
	exec("ANALYZE call_participants")
	rows, e := db.Query(ctx, `EXPLAIN (ANALYZE,BUFFERS) SELECT cs.id,cs.created_at FROM call_sessions cs
 JOIN call_participants cp ON cp.call_id=cs.id AND cp.user_id=$1
 JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=$1
 WHERE cs.status IN ('ended','cancelled') AND cs.conversation_id=$2 ORDER BY cs.created_at DESC,cs.id DESC LIMIT 101`, viewer, direct)
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	var lines []string
	for rows.Next() {
		var line string
		if e = rows.Scan(&line); e != nil {
			t.Fatal(e)
		}
		lines = append(lines, line)
		t.Log("CALL_HISTORY_PLAN", line)
	}
	if e = rows.Err(); e != nil || !strings.Contains(strings.Join(lines, "\n"), "Execution Time:") {
		t.Fatal(e)
	}
}
