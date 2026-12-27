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
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelMembershipNoticeRecoveryIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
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
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, sql, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var users [3]int64
	var names, tokens [3]string
	stamp := time.Now().UnixNano()
	for i := range users {
		names[i] = fmt.Sprintf("membership_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
		session := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "membership-recovery-fixture-"+session, users[i], session)
		tokens[i], err = authx.Sign("membership-recovery-fixture", users[i], names[i], names[i], session)
		if err != nil {
			t.Fatal(err)
		}
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", users[i], session)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", users[i], session)
		if n, err := rdb.Exists(ctx, active, revoked).Result(); err != nil || n != 0 {
			t.Fatal("fixture session cache already occupied", err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, active, revoked).Err(); err != nil {
				t.Error(err)
			}
		})
	}
	for _, user := range users {
		pattern := fmt.Sprintf("chatnet:rate:feed:travel-*:*:%d", user)
		initial := rdb.Scan(ctx, 0, pattern, 100).Iterator()
		if initial.Next(ctx) || initial.Err() != nil {
			t.Fatal("fixture rate key occupied", initial.Err())
		}
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			it := rdb.Scan(c, 0, pattern, 100).Iterator()
			var keys []string
			for it.Next(c) {
				keys = append(keys, it.Val())
			}
			if e := it.Err(); e != nil {
				t.Error(e)
				return
			}
			if len(keys) > 0 {
				if e := rdb.Del(c, keys...).Err(); e != nil {
					t.Error(e)
				}
			}
		})
	}
	trip := uuid.NewString()
	exec(t, "INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'membership recovery fixture','fixture destination','2026-12-25','2026-12-30')", users[0], trip)
	cleanupSQL(t, "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", users[0], trip)
	s := &server{db: db, redis: rdb, jwtSecret: "membership-recovery-fixture"}
	mux := s.routes()
	base := fmt.Sprintf("/api/feed/travel/me/trips/%s", trip)
	invite := base + "/members/" + names[1]
	accept := "/api/feed/travel/me/invitations/" + names[0] + "/" + trip
	shared := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/packing"
	call := func(t *testing.T, actor int, method, path, body string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor=%d method=%s HTTP%d want%d", actor, method, w.Code, want)
		}
		return w.Body.Bytes()
	}
	call(t, 0, http.MethodPut, invite, "", 204)
	call(t, 1, http.MethodPut, accept, "", 204)
	type notice struct {
		id              int64
		created         time.Time
		read, dismissed *time.Time
	}
	readNotice := func(t *testing.T, user, actor int, kind string) notice {
		t.Helper()
		var n notice
		if e := db.QueryRow(ctx, "SELECT id,created_at,read_at,dismissed_at FROM travel_notifications WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 AND actor_id=$4 AND kind=$5", users[0], trip, users[user], users[actor], kind).Scan(&n.id, &n.created, &n.read, &n.dismissed); e != nil {
			t.Fatal(e)
		}
		return n
	}
	inviteNotice := readNotice(t, 1, 0, "travel_invite")
	acceptNotice := readNotice(t, 0, 1, "travel_accepted")
	call(t, 1, http.MethodPost, fmt.Sprintf("/api/feed/mentions/%d/read", inviteNotice.id), "", 204)
	call(t, 0, http.MethodPost, fmt.Sprintf("/api/feed/mentions/%d/read", acceptNotice.id), "", 204)
	inviteNotice = readNotice(t, 1, 0, "travel_invite")
	acceptNotice = readNotice(t, 0, 1, "travel_accepted")
	if inviteNotice.read == nil || acceptNotice.read == nil {
		t.Fatal("fixture read notices missing")
	}
	call(t, 0, http.MethodDelete, invite, "", 204)
	durable := func(t *testing.T) string {
		t.Helper()
		var raw string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
          'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY member_id),'[]'::jsonb) FROM travel_trip_members m WHERE user_id=$1 AND trip_id=$2::uuid),
          'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]'::jsonb) FROM travel_notifications n WHERE trip_owner_id=$1 AND trip_id=$2::uuid))::text`, users[0], trip).Scan(&raw); e != nil {
			t.Fatal(e)
		}
		return raw
	}
	checkState := func(t *testing.T, state string) {
		t.Helper()
		var members []travelMember
		if json.Unmarshal(call(t, 0, http.MethodGet, base+"/members", "", 200), &members) != nil {
			t.Fatal("invalid member list")
		}
		var invitations []travelInvitation
		if json.Unmarshal(call(t, 1, http.MethodGet, "/api/feed/travel/me/invitations", "", 200), &invitations) != nil {
			t.Fatal("invalid invitation list")
		}
		var ours []travelInvitation
		for _, v := range invitations {
			if v.ID == trip {
				ours = append(ours, v)
			}
		}
		want := 0
		access := 404
		if state != "absent" {
			want = 1
		}
		if state == "accepted" {
			access = 200
		}
		if len(members) != want || len(ours) != want {
			t.Fatalf("membership state %s count=%d/%d", state, len(members), len(ours))
		}
		if want == 1 && (members[0].Username != names[1] || members[0].Accepted != (state == "accepted") || ours[0].Owner != names[0] || ours[0].Accepted != (state == "accepted")) {
			t.Fatal("membership view mismatch")
		}
		call(t, 1, http.MethodGet, shared, "", access)
		call(t, 2, http.MethodGet, shared, "", 404)
		for actor := range users {
			var all []postMention
			if json.Unmarshal(call(t, actor, http.MethodGet, "/api/feed/mentions", "", 200), &all) != nil {
				t.Fatal("invalid notification list")
			}
			var found []postMention
			for _, n := range all {
				if n.TripID == trip {
					found = append(found, n)
				}
			}
			n := 0
			var expected notice
			kind := ""
			if actor == 1 && state != "absent" {
				n = 1
				expected = inviteNotice
				kind = "travel_invite"
			}
			if actor == 0 && state == "accepted" {
				n = 1
				expected = acceptNotice
				kind = "travel_accepted"
			}
			if len(found) != n {
				t.Fatalf("actor%d trip notice count=%d want%d", actor, len(found), n)
			}
			if n == 1 && (found[0].ID != expected.id || found[0].Kind != kind || found[0].TripOwnerID != users[0]) {
				t.Fatal("notification identity changed")
			}
		}
	}
	var channels [3]<-chan *redis.Message
	for i := range users {
		sub := rdb.Subscribe(ctx, authx.UserChannel(users[i]))
		defer sub.Close()
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	events := func(t *testing.T, resources bool, inboxActor int) {
		t.Helper()
		for i, ch := range channels {
			marker := fmt.Sprintf("trip-membership-fixture-%d-%d-%d", stamp, i, time.Now().UnixNano())
			c, stop := context.WithTimeout(ctx, 3*time.Second)
			if n, e := rdb.Publish(c, authx.UserChannel(users[i]), marker).Result(); e != nil || n < 1 {
				stop()
				t.Fatal("fixture marker publish failed", e)
			}
			updates, notices := 0, 0
		read:
			for {
				select {
				case v, ok := <-ch:
					if !ok || v == nil {
						stop()
						t.Fatal("fixture subscription closed")
					}
					if v.Payload == marker {
						break read
					}
					switch v.Payload {
					case `{"type":"travel.updated","conversationId":0,"travelScope":"resources"}`:
						updates++
					case `{"type":"feed.notification.updated","conversationId":0}`:
						notices++
					default:
						stop()
						t.Fatalf("unexpected trip event actor%d", i)
					}
				case <-c.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			wantResources, wantInbox := 0, 0
			if resources && i < 2 {
				wantResources = 1
			}
			if i == inboxActor {
				wantInbox = 1
			}
			if updates != wantResources || notices != wantInbox {
				t.Fatalf("actor%d resources/inbox=%d/%d want=%d/%d", i, updates, notices, wantResources, wantInbox)
			}
		}
	}
	checkState(t, "absent")
	before := durable(t)
	faultNotice := func(t *testing.T, id int64) {
		t.Helper()
		ident := pgx.Identifier{fmt.Sprintf("travel_notice_recovery_%d_%d", stamp, id)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture travel notice commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON travel_notifications DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.trip_owner_id=%d AND NEW.trip_id='%s'::uuid) EXECUTE FUNCTION %s()", ident, id, users[0], trip, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON travel_notifications")
	}
	t.Run("reinvite commit fault", func(t *testing.T) {
		faultNotice(t, inviteNotice.id)
		call(t, 0, http.MethodPut, invite, "", 503)
		checkState(t, "absent")
		if durable(t) != before {
			t.Fatal("failed invitation changed hidden read notices")
		}
		events(t, false, -1)
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodPut, invite, "", 204)
	checkState(t, "pending")
	events(t, true, 1)
	reactivated := readNotice(t, 1, 0, "travel_invite")
	if reactivated.id != inviteNotice.id || reactivated.read != nil || reactivated.dismissed != nil || !reactivated.created.After(inviteNotice.created) {
		t.Fatal("invitation not reactivated exactly once")
	}
	pending := durable(t)
	call(t, 0, http.MethodPut, invite, "", 204)
	if durable(t) != pending {
		t.Fatal("duplicate invitation changed state")
	}
	events(t, false, -1)
	t.Run("accept commit fault", func(t *testing.T) {
		faultNotice(t, acceptNotice.id)
		call(t, 1, http.MethodPut, accept, "", 503)
		checkState(t, "pending")
		if durable(t) != pending {
			t.Fatal("failed acceptance changed membership or notices")
		}
		events(t, false, -1)
	})
	if t.Failed() {
		return
	}
	call(t, 1, http.MethodPut, accept, "", 204)
	checkState(t, "accepted")
	events(t, true, 0)
	accepted := readNotice(t, 0, 1, "travel_accepted")
	if accepted.id != acceptNotice.id || accepted.read != nil || accepted.dismissed != nil || !accepted.created.After(acceptNotice.created) {
		t.Fatal("acceptance notice not reactivated")
	}
	after := durable(t)
	call(t, 1, http.MethodPut, accept, "", 204)
	if durable(t) != after {
		t.Fatal("duplicate acceptance changed state")
	}
	events(t, false, -1)
	t.Run("revoke commit fault", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("travel_member_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture travel revoke commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER DELETE ON travel_trip_members DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.user_id=%d AND OLD.trip_id='%s'::uuid AND OLD.member_id=%d) EXECUTE FUNCTION %s()", ident, users[0], trip, users[1], ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON travel_trip_members")
		call(t, 0, http.MethodDelete, invite, "", 503)
		checkState(t, "accepted")
		if durable(t) != after {
			t.Fatal("failed revocation changed access or notices")
		}
		events(t, false, -1)
	})
	if t.Failed() {
		return
	}
	call(t, 0, http.MethodDelete, invite, "", 204)
	checkState(t, "absent")
	events(t, true, -1)
	final := durable(t)
	call(t, 0, http.MethodDelete, invite, "", 204)
	if durable(t) != final {
		t.Fatal("duplicate revocation changed state")
	}
	events(t, false, -1)
}
