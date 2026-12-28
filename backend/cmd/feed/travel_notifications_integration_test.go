package main

import (
	"context"
	"encoding/json"
	"fmt"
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

func TestTravelNotificationsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var names, tokens, sessions [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "travel-notice-fixture"
	for i := range ids {
		names[i] = fmt.Sprintf("tn_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i], ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := firstBucket; bucket <= end; bucket++ {
				for _, scope := range []string{"travel-invite-write", "travel-member-write", "travel-stage-editor", "travel-stage-write"} {
					owned = append(owned, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("travel notification fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("travel notification fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("travel notification fixture keys remain", err)
		}
	}()
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'Fixture','Fixture','2026-12-24','2026-12-27')", ids[0], trip)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := s.routes()
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s actor %d: %d want %d %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	inbox := func(actor int, kind string) []postMention {
		t.Helper()
		var all []postMention
		if err := json.Unmarshal(req(actor, "GET", "/api/feed/mentions", "", 200), &all); err != nil {
			t.Fatal(err)
		}
		out := []postMention{}
		for _, n := range all {
			if n.TripID == trip && (kind == "" || n.Kind == kind) {
				if n.TripOwnerID != ids[0] {
					t.Fatal("wrong owner", n)
				}
				out = append(out, n)
			}
		}
		return out
	}
	check := func(actor int, kind string, want int) {
		t.Helper()
		if n := len(inbox(actor, kind)); n != want {
			t.Fatalf("%s actor %d got %d want %d", kind, actor, n, want)
		}
	}
	base := "/api/feed/travel/me/trips/" + trip
	invite := func(actor int) { req(0, "PUT", base+"/members/"+names[actor], "", 204) }
	accept := func(actor int) { req(actor, "PUT", "/api/feed/travel/me/invitations/"+names[0]+"/"+trip, "", 204) }
	invite(1)
	invite(1)
	check(1, "travel_invite", 1)
	check(0, "travel_invite", 0)
	accept(1)
	accept(1)
	check(0, "travel_accepted", 1)
	invite(2)
	accept(2)
	check(0, "travel_accepted", 2)
	invite(3)
	req(0, "PUT", base+"/members/"+names[1]+"/editor", `{"canEdit":true}`, 200)
	stage := uuid.NewString()
	stagePath := base + "/stages/" + stage
	req(0, "PUT", stagePath, `{"day":"2026-12-24","name":"Station"}`, 204)
	req(0, "PUT", stagePath, `{"day":"2026-12-24","note":"Edit 1","version":1}`, 204)
	req(0, "PUT", stagePath, `{"day":"2026-12-24","note":"Edit 2","version":2}`, 204)
	check(1, "travel_stage_changed", 1)
	check(2, "travel_stage_changed", 1)
	check(0, "travel_stage_changed", 0)
	check(3, "travel_stage_changed", 0)
	if n := inbox(1, "travel_stage_changed")[0]; n.StageDay != "2026-12-24" || n.Author != names[0] {
		t.Fatal("missing editor/day", n)
	}
	shared := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/stages/" + stage
	req(1, "PUT", shared, `{"day":"2026-12-24","note":"Member edit","version":3}`, 204)
	check(0, "travel_stage_changed", 1)
	check(1, "travel_stage_changed", 1)
	check(2, "travel_stage_changed", 2)
	// Same actor/day after ten minutes creates a fresh notification.
	exec("UPDATE travel_notifications SET created_at=NOW()-INTERVAL '11 minutes' WHERE trip_id=$1::uuid AND actor_id=$2 AND kind='travel_stage_changed'", trip, ids[0])
	req(0, "PUT", stagePath, `{"day":"2026-12-24","note":"After window","version":4}`, 204)
	check(1, "travel_stage_changed", 2)
	check(2, "travel_stage_changed", 3)
	n := inbox(2, "travel_stage_changed")[0]
	accepted := inbox(1, "travel_stage_changed")
	actorNotice := inbox(0, "travel_stage_changed")[0]
	// The publisher rechecks durable visibility synchronously. A marker on
	// the same subscription drains its exact recipients without a fixed wait.
	publishAndCheck := func(notices []int64, recipients ...int) {
		t.Helper()
		channels := make([]string, len(ids))
		for i, id := range ids {
			channels[i] = authx.UserChannel(id)
		}
		sub := rdb.Subscribe(ctx, channels...)
		defer sub.Close()
		for range channels {
			if _, e := sub.Receive(ctx); e != nil {
				t.Fatal(e)
			}
		}
		want := make(map[string]bool, len(recipients))
		for _, actor := range recipients {
			want[channels[actor]] = true
		}
		s.publishTravelNotices(ctx, notices)
		wait, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		marker := "travel-notice-fixture-" + uuid.NewString()
		if count, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || count != 1 {
			t.Fatalf("travel notice marker subscribers=%d: %v", count, e)
		}
		for {
			msg, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			if !want[msg.Channel] || msg.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
				t.Fatalf("unexpected or duplicate travel notice: %v", msg)
			}
			delete(want, msg.Channel)
		}
		if len(want) != 0 {
			t.Fatal("missing travel notice recipients", want)
		}
	}
	batch := []int64{accepted[0].ID, accepted[1].ID, n.ID, accepted[0].ID}
	publishAndCheck(batch, 1, 2)
	publishAndCheck([]int64{actorNotice.ID}, 0)
	req(1, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", n.ID), "", 404)
	req(2, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", n.ID), "", 204)
	for _, pair := range [][2]int64{{ids[0], ids[2]}, {ids[2], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		check(2, "", 0)
		publishAndCheck(batch, 1)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		publishAndCheck(batch, 1, 2)
	}
	req(0, "DELETE", base+"/members/"+names[2], "", 204)
	check(2, "", 0)
	req(2, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", n.ID), "", 404)
	// A formerly eligible recipient cannot receive an old notice after removal,
	// while unrelated eligible recipients still receive exactly one invalidation.
	publishAndCheck(batch, 1)
	req(0, "PUT", stagePath, `{"day":"2026-12-25","note":"Other day","version":5}`, 204)
	check(2, "", 0)
	req(1, "DELETE", "/api/feed/travel/me/invitations/"+names[0]+"/"+trip, "", 204)
	check(1, "", 0)
	check(0, "travel_accepted", 0)
	// Removed recipients and notices from a former editor are both ineligible.
	publishAndCheck(append(batch, actorNotice.ID))
}
