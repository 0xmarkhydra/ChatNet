package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

func TestGroupReminderCancelDispatchRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	room := f.group(t, false)
	const secret = "reminder-recovery-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, f.users[3])
	for i, user := range f.users {
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", user, sid)
		var err error
		f.tokens[i], err = authx.Sign(secret, user, "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: f.db, redis: f.rdb}
	f.mux = http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"GET /api/conversations/{id}/activities":                 s.listGroupActivities,
		"POST /api/conversations/{id}/activities":                s.createGroupActivity,
		"DELETE /api/conversations/{id}/activities/{activityId}": s.cancelGroupReminder,
	} {
		f.mux.Handle(route, authx.SessionMiddleware(secret, f.db, h))
	}
	base := fmt.Sprintf("/api/conversations/%d/activities", room)
	create := func(title string, minutes, offset int) int64 {
		t.Helper()
		body := fmt.Sprintf(`{"kind":"reminder","title":%q,"scheduledAt":%q,"remindBeforeMinutes":%d,"pin":true}`, title, time.Now().Add(time.Duration(minutes)*time.Minute).UTC().Format(time.RFC3339Nano), offset)
		var v struct {
			ID int64 `json:"activityId"`
		}
		if err := json.Unmarshal(f.request(t, 0, "POST", base, body, 201).Body.Bytes(), &v); err != nil || v.ID == 0 {
			t.Fatal("reminder creation failed", err)
		}
		return v.ID
	}
	pending := create("Giữ lịch", 60, 0)
	due := create("Đến giờ", 20, 30)
	cancelPath := fmt.Sprintf("%s/%d", base, pending)
	var channels [5]<-chan *redis.Message
	for i := range channels {
		sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
		defer sub.Close()
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	checkEvents := func(kind string, n int) {
		t.Helper()
		for i, ch := range channels {
			ctx, cancel := context.WithTimeout(f.ctx, 3*time.Second)
			marker := fmt.Sprintf("reminder-recovery-%d-%d-%d", room, i, time.Now().UnixNano())
			count, err := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result()
			if err != nil || count < 1 {
				cancel()
				t.Fatal("marker publish failed", err)
			}
			received := 0
		read:
			for {
				select {
				case m, ok := <-ch:
					if !ok || m == nil {
						cancel()
						t.Fatal("subscription closed")
					}
					if m.Payload == marker {
						break read
					}
					var ev realtimeEvent
					if json.Unmarshal([]byte(m.Payload), &ev) != nil || ev.Type != kind || (kind == "group.activity" && ev.ConversationID != room) {
						cancel()
						t.Fatalf("unexpected event for actor %d", i)
					}
					received++
				case <-ctx.Done():
					cancel()
					t.Fatal("marker timeout")
				}
			}
			cancel()
			want := 0
			if i < n {
				want = 1
			}
			if received != want {
				t.Fatalf("actor %d events %d want %d", i, received, want)
			}
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := f.db.QueryRow(f.ctx, `SELECT jsonb_build_object(
		    'activities',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_activities a WHERE conversation_id=$1),
		    'notifications',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM activity_notifications n WHERE conversation_id=$1),
		    'events',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM group_activity_events e WHERE conversation_id=$1))::text`, room).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	views := func() [4]string {
		t.Helper()
		var got [4]string
		for i := range got {
			got[i] = f.request(t, i, "GET", base, "", 200).Body.String()
		}
		return got
	}
	fault := func(table, operation, predicate string, run func()) {
		t.Helper()
		before, prior := snapshot(), views()
		ident := pgx.Identifier{fmt.Sprintf("reminder_commit_%d", room)}.Sanitize()
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture reminder commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, operation, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		run()
		if snapshot() != before || views() != prior {
			t.Fatal("failed reminder mutation changed committed state or view")
		}
		checkEvents("", 0)
	}
	fault("group_activities", "UPDATE", fmt.Sprintf("NEW.id=%d", pending), func() { f.request(t, 1, "DELETE", cancelPath, "", 500) })
	fault("activity_notifications", "UPDATE", fmt.Sprintf("NEW.activity_id=%d", pending), func() { f.request(t, 1, "DELETE", cancelPath, "", 500) })
	before := snapshot()
	f.request(t, 2, "DELETE", cancelPath, "", 403)
	f.request(t, 4, "DELETE", cancelPath, "", 403)
	if snapshot() != before {
		t.Fatal("unauthorized cancellation changed state")
	}
	checkEvents("", 0)
	f.request(t, 1, "DELETE", cancelPath, "", 200)
	checkEvents("group.activity", 4)
	f.count(t, 1, "SELECT count(*) FROM group_activities WHERE id=$1 AND reminder_cancelled_at IS NOT NULL AND pinned_at IS NULL AND pinned_by IS NULL AND reminder_notified_at IS NULL", pending)
	f.count(t, 3, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND dismissed_at IS NOT NULL", pending)
	before = snapshot()
	f.request(t, 0, "DELETE", cancelPath, "", 200)
	checkEvents("", 0)
	if before != snapshot() {
		t.Fatal("cancellation replay mutated state")
	}
	// Privacy and notification preferences change after creation but before dispatch.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", f.users[3], f.users[0])
	exec("INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications) VALUES($1,$2,FALSE)", room, f.users[2])
	f.request(t, 4, "GET", base, "", 403)
	failDispatch := func() {
		processed, err := s.processGroupReminder(f.ctx)
		if processed || err == nil {
			t.Fatal("expected dispatch commit failure")
		}
	}
	fault("activity_notifications", "INSERT", fmt.Sprintf("NEW.activity_id=%d AND NEW.event_id=-%d", due, due), failDispatch)
	fault("group_activities", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.reminder_notified_at IS NOT NULL", due), failDispatch)
	processed, err := s.processGroupReminder(f.ctx)
	if !processed || err != nil {
		t.Fatal("retry dispatch failed", err)
	}
	checkEvents("feed.notification.updated", 2)
	f.count(t, 1, "SELECT count(*) FROM group_activities WHERE id=$1 AND reminder_notified_at IS NOT NULL AND reminder_cancelled_at IS NULL AND pinned_at IS NOT NULL", due)
	f.count(t, 2, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1 AND user_id IN ($2,$3) AND dismissed_at IS NULL", due, f.users[1], f.users[2])
	f.count(t, 2, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1", due)
	f.count(t, 0, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1", pending)
	before = snapshot()
	if processed, err = s.processGroupReminder(f.ctx); processed || err != nil {
		t.Fatal("duplicate dispatch", err)
	}
	checkEvents("", 0)
	if err = database.Migrate(f.ctx, f.db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before {
		t.Fatal("migration replay or empty worker changed reminder data")
	}
}
