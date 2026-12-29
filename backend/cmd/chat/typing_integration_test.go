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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTypingActivityIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := disposableChatDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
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
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var ids [3]int64
	var tokens [3]string
	for i := range ids {
		name := fmt.Sprintf("activity_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("activity-fixture", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	makeRoom := func(kind string, members []int64) int64 {
		t.Helper()
		var room int64
		if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,'activity fixture',$2) RETURNING id", kind, ids[0]).Scan(&room); e != nil {
			t.Fatal(e)
		}
		for _, id := range members {
			exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, id)
		}
		return room
	}
	direct := makeRoom("direct", ids[:2])
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	group := makeRoom("group", ids[:])
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	rateKey := func(actor int, room int64) string {
		return fmt.Sprintf("chatnet:typing:%d:%d", room, ids[actor])
	}
	var keys []string
	for _, room := range []int64{direct, group} {
		for i := range ids {
			keys = append(keys, rateKey(i, room))
		}
	}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("fixture activity keys already occupied", err)
	}
	defer func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if err := rdb.Del(c, keys...).Err(); err != nil {
			t.Error(err)
		}
	}()
	var lastCall time.Time
	// Every emitted event must install the real production TTL. Test the full
	// natural expiry once; later activity cases advance only their own key.
	checkExpiry := func(actor int, room int64) time.Duration {
		t.Helper()
		k := rateKey(actor, room)
		expiry, err := rdb.PExpireTime(ctx, k).Result()
		if err != nil || expiry <= 0 {
			t.Fatal("activity key lacks real expiry", err)
		}
		ttl, err := rdb.PTTL(ctx, k).Result()
		if err != nil || ttl <= 0 || ttl > typingRateWindow {
			t.Fatalf("activity TTL %s", ttl)
		}
		now, err := rdb.Time(ctx).Result()
		if err != nil || expiry.Milliseconds() < lastCall.UnixMilli()+typingRateWindow.Milliseconds() || expiry.Milliseconds() > now.UnixMilli()+typingRateWindow.Milliseconds() {
			t.Fatal("activity expiration does not match the full rate window", err)
		}
		return expiry
	}
	waitExpiry := func(actor int, room int64, shorten bool) {
		t.Helper()
		key := rateKey(actor, room)
		if shorten {
			if _, err := rdb.PExpire(ctx, key, time.Millisecond).Result(); err != nil {
				t.Fatal(err)
			}
		}
		c, stop := context.WithTimeout(ctx, typingRateWindow+2*time.Second)
		defer stop()
		for {
			ttl, err := rdb.PTTL(c, key).Result()
			if err != nil {
				t.Fatal(err)
			}
			if ttl < 0 {
				n, err := rdb.Exists(c, key).Result()
				if err != nil || n != 0 {
					t.Fatal("typing key exists without expiry", err)
				}
				return
			}
			timer := time.NewTimer(max(ttl, time.Millisecond))
			select {
			case <-timer.C:
			case <-c.Done():
				timer.Stop()
				t.Fatal("typing key did not expire", c.Err())
			}
		}
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("POST /api/conversations/{id}/typing", authx.Middleware("activity-fixture", http.HandlerFunc(s.sendTyping)))
	call := func(actor int, room int64, body string, status int) {
		t.Helper()
		var err error
		lastCall, err = rdb.Time(ctx).Result()
		if err != nil {
			t.Fatal(err)
		}
		r := httptest.NewRequest("POST", fmt.Sprintf("/api/conversations/%d/typing", room), strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("activity %q: %d want %d: %s", body, w.Code, status, w.Body.String())
		}
	}
	subs := make([]*redis.PubSub, 3)
	channels := make([]<-chan *redis.Message, 3)
	for i := range subs {
		subs[i] = rdb.Subscribe(ctx, userChannel(ids[i]))
		defer subs[i].Close()
		if _, err = subs[i].Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = subs[i].Channel()
	}
	expect := func(actor, recipient int, room int64, activity string) {
		t.Helper()
		select {
		case m, ok := <-channels[recipient]:
			if !ok || m == nil {
				t.Fatal("fixture subscription closed")
			}
			var event realtimeEvent
			if e := json.Unmarshal([]byte(m.Payload), &event); e != nil || event.Type != "conversation.typing" || event.Activity != activity || event.ConversationID != room || event.SenderID != ids[actor] || event.DisplayName == "" {
				t.Fatalf("wrong event: %+v %v", event, e)
			}
		case <-time.After(2 * time.Second):
			t.Fatal("missing activity")
		}
		checkExpiry(actor, room)
	}
	// The handler publishes synchronously. A marker on the same channel proves
	// no earlier event arrived, without relying on a fixed quiet period.
	none := func(recipient int) {
		t.Helper()
		marker := fmt.Sprintf("typing-fixture-%d-%d", ids[recipient], time.Now().UnixNano())
		c, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		if n, err := rdb.Publish(c, userChannel(ids[recipient]), marker).Result(); err != nil || n < 1 {
			t.Fatal("fixture marker failed", err)
		}
		select {
		case m, ok := <-channels[recipient]:
			if !ok || m == nil || m.Payload != marker {
				t.Fatal("unexpected activity before marker")
			}
		case <-c.Done():
			t.Fatal("fixture marker timeout")
		}
	}
	call(2, direct, "", 403)
	for _, bad := range []string{`{"activity":"walking"}`, `{"activity":""}`, `{"activity":4}`, `{"activity":null}`, `{"activity":`, `{} {}`} {
		call(0, direct, bad, 400)
	}
	call(0, direct, "", 204)
	expect(0, 1, direct, "typing")
	expiry := checkExpiry(0, direct)
	call(0, direct, `{"activity":"recording"}`, 204)
	none(1)
	none(0)
	if got, err := rdb.PExpireTime(ctx, rateKey(0, direct)).Result(); err != nil || (got > 0 && got != expiry) {
		t.Fatal("suppressed event refreshed activity expiry", err)
	}
	waitExpiry(0, direct, false)
	call(0, direct, `{"activity":"recording"}`, 204)
	expect(0, 1, direct, "recording")
	waitExpiry(0, direct, true)
	call(0, direct, `{"activity":"uploading"}`, 204)
	expect(0, 1, direct, "uploading")
	waitExpiry(0, direct, true)
	call(0, direct, `{"activity":"typing"}`, 204)
	expect(0, 1, direct, "typing")
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	call(0, direct, "", 403)
	call(1, direct, `{"activity":"recording"}`, 403)
	none(0)
	none(1)
	call(0, group, `{"activity":"uploading"}`, 204)
	expect(0, 2, group, "uploading")
	none(1)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	waitExpiry(0, direct, true)
	call(0, direct, `{}`, 204)
	expect(0, 1, direct, "typing")
}

// A typing event must have the same payload for every member, including
// recipients across a publish batch boundary.
func TestTypingGroupFanoutIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableChatDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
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
	prefix := fmt.Sprintf("typing_fanout_%d_", time.Now().UnixNano())
	var ids []int64
	if err = db.QueryRow(ctx, `WITH inserted AS (
 INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||n||'@example.invalid',$1||n,'!','Fixture member'
 FROM generate_series(1,131) n RETURNING id)
 SELECT array_agg(id ORDER BY id) FROM inserted`, prefix).Scan(&ids); err != nil {
		t.Fatal(err)
	}
	defer func() {
		if _, e := db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); e != nil {
			t.Error(e)
		}
	}()
	if len(ids) != 131 {
		t.Fatal("fixture member count")
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Typing fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer func() {
		if _, e := db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room); e != nil {
			t.Error(e)
		}
	}()
	if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,id,CASE WHEN id=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) id", room, ids[0], ids); err != nil {
		t.Fatal(err)
	}
	recipients := ids[1:]
	channels := make([]string, len(recipients))
	want := make(map[string]bool, len(recipients))
	for i, id := range recipients {
		channels[i] = userChannel(id)
		want[channels[i]] = true
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb}
	for _, activity := range []string{"typing", "recording", "uploading"} {
		ev := realtimeEvent{Type: "conversation.typing", ConversationID: room, SenderID: ids[0], DisplayName: "Fixture member", Activity: activity}
		payload, err := json.Marshal(ev)
		if err != nil {
			t.Fatal(err)
		}
		s.publishConversationEvent(ctx, recipients, ev)
		marker := prefix + activity
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		if count, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || count != 1 {
			stop()
			t.Fatal("fixture marker", count, err)
		}
		seen := map[string]bool{}
		for {
			m, err := sub.ReceiveMessage(wait)
			if err != nil {
				stop()
				t.Fatal(err)
			}
			if m.Channel == channels[0] && m.Payload == marker {
				break
			}
			if !want[m.Channel] || seen[m.Channel] || m.Payload != string(payload) {
				stop()
				t.Fatal("unexpected typing fanout")
			}
			seen[m.Channel] = true
		}
		stop()
		if len(seen) != len(recipients) {
			t.Fatalf("activity %s: %d recipients, want %d", activity, len(seen), len(recipients))
		}
	}
}
