package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGroupMemberBatchContractsIntegration(t *testing.T) {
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
	qt := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = qt
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("groupbatch_%d", time.Now().UnixNano())
	var ids []int64
	var names []string
	defer func() {
		if len(ids) > 0 {
			if _, err := db.Exec(context.Background(), `DELETE FROM conversations WHERE created_by=$1`, ids[0]); err != nil {
				t.Error(err)
			}
			if _, err := db.Exec(context.Background(), `DELETE FROM users WHERE id=ANY($1::bigint[])`, ids); err != nil {
				t.Error(err)
			}
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := 0; i < 52; i++ {
		name := fmt.Sprintf("%s_%d", prefix, i)
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		ids = append(ids, id)
		names = append(names, name)
		if i > 0 && i <= 50 {
			exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')`, ids[0], id)
		}
	}
	firstBucket := time.Now().Unix() / 3600
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:community:create:%d:%d", bucket, ids[0]))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("group batch fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("group batch fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("group batch fixture keys remain", err)
		}
	}()
	token, err := authx.Sign("fixture-only", ids[0], names[0], "owner")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	call := func(handler http.HandlerFunc, group int64, body any, want int) ([]byte, int64, int64) {
		t.Helper()
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		r := httptest.NewRequest(http.MethodPost, "/api/conversations/groups", strings.NewReader(string(raw))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		if group != 0 {
			r.SetPathValue("id", strconv.FormatInt(group, 10))
		}
		w := httptest.NewRecorder()
		qt.queries.Store(0)
		rt.trips.Store(0)
		authx.Middleware("fixture-only", handler).ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("status=%d want=%d body=%s", w.Code, want, w.Body.String())
		}
		return w.Body.Bytes(), qt.queries.Load(), rt.trips.Load()
	}
	groupBody := func(names []string) map[string]any {
		return map[string]any{"name": "batch fixture", "usernames": names}
	}
	missing := "missing_fixture"
	resolved, notFound := s.resolveGroupMembers(ctx, ids[0], names[0], []string{"  " + strings.ToUpper(names[1]) + "  ", names[0], names[1], missing, missing})
	if !reflect.DeepEqual(resolved, []int64{ids[0], ids[1]}) || !reflect.DeepEqual(notFound, []string{missing, missing}) {
		t.Fatalf("lookup changed: %v %v", resolved, notFound)
	}
	// Observe every fixture actor, including the nonfriend outsider. Marker
	// is sent only after synchronous publications and after command budgets.
	channels := make([]string, len(ids))
	for i, id := range ids {
		channels[i] = userChannel(id)
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	checkEvents := func(group int64, kind string, payload *conversation) {
		t.Helper()
		expected := map[string]bool{}
		if kind != "" {
			for _, channel := range channels[:51] {
				expected[channel] = true
			}
		}
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "group-batch-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			var event realtimeEvent
			if !expected[msg.Channel] || json.Unmarshal([]byte(msg.Payload), &event) != nil || !reflect.DeepEqual(event, realtimeEvent{Type: kind, ConversationID: group, Conversation: payload}) {
				t.Fatal("unexpected or duplicate group batch event")
			}
			delete(expected, msg.Channel)
		}
		if len(expected) != 0 {
			t.Fatalf("missing %d group batch events", len(expected))
		}
	}
	call(s.createGroup, 0, groupBody([]string{names[1], names[51]}), 403)
	for _, pair := range [][2]int64{{ids[0], ids[50]}, {ids[50], ids[0]}} {
		exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, pair[0], pair[1])
		call(s.createGroup, 0, groupBody([]string{names[1], names[50]}), 403)
		exec(`DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, pair[0], pair[1])
	}
	var groups int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM conversations WHERE created_by=$1`, ids[0]).Scan(&groups); err != nil || groups != 0 {
		t.Fatal("failed group creation left a partial group")
	}
	checkEvents(0, "", nil)
	// One Redis call counts the hourly group limit, the other publishes the events.
	raw, q, trips := call(s.createGroup, 0, groupBody(names[1:51]), 201)
	var created conversation
	if err := json.Unmarshal(raw, &created); err != nil || created.MemberCount != 51 || q > 6 || trips != 2 {
		t.Fatalf("create count=%d SQL=%d Redis=%d err=%v", created.MemberCount, q, trips, err)
	}
	checkEvents(created.ID, "conversation.created", &created)
	var ownerGroup int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','invite fixture',$1) RETURNING id`, ids[0]).Scan(&ownerGroup); err != nil {
		t.Fatal(err)
	}
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')`, ownerGroup, ids[0])
	invite := func(names []string) map[string]any { return map[string]any{"usernames": names} }
	call(s.addGroupMembers, ownerGroup, invite([]string{names[1], missing, missing}), 400)
	call(s.addGroupMembers, ownerGroup, invite([]string{names[1], names[0]}), 403)
	call(s.addGroupMembers, ownerGroup, invite([]string{names[1], names[51]}), 403)
	for _, pair := range [][2]int64{{ids[0], ids[50]}, {ids[50], ids[0]}} {
		exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, pair[0], pair[1])
		call(s.addGroupMembers, ownerGroup, invite([]string{names[1], names[50]}), 403)
		exec(`DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, pair[0], pair[1])
	}
	var count int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM conversation_members WHERE conversation_id=$1`, ownerGroup).Scan(&count); err != nil || count != 1 {
		t.Fatal("failed invitations inserted partial members")
	}
	reverseNames := slices.Clone(names[1:51])
	slices.Reverse(reverseNames)
	expected := slices.Clone(ids[1:51])
	slices.Reverse(expected)
	reverseNames[0] = "@" + strings.ToUpper(reverseNames[0])
	checkEvents(0, "", nil)
	// Reject COMMIT after all 50 membership rows and the audit were written.
	// No partial members, audit or notifications may survive the rollback.
	func() {
		name := fmt.Sprintf("group_batch_commit_%d", ownerGroup)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture batch commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON group_admin_audit DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.action='member.added') EXECUTE FUNCTION %s()", name, ownerGroup, name))
		defer exec("DROP TRIGGER " + name + " ON group_admin_audit")
		raw, _, _ := call(s.addGroupMembers, ownerGroup, invite(reverseNames), 500)
		if !strings.Contains(string(raw), "cannot add group members") {
			t.Fatal("wrong batch failure phase")
		}
		var members, audits int
		if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role='owner'),(SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='member.added')`, ownerGroup, ids[0]).Scan(&members, &audits); err != nil || members != 1 || audits != 0 {
			t.Fatal("owner or audit changed after rollback", err)
		}
		if err := db.QueryRow(ctx, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1", ownerGroup).Scan(&members); err != nil || members != 1 {
			t.Fatal("partial membership after COMMIT failure", err)
		}
		checkEvents(0, "", nil)
	}()
	raw, q, trips = call(s.addGroupMembers, ownerGroup, invite(reverseNames), 200)
	var added struct {
		IDs   []int64 `json:"addedUserIds"`
		Count int     `json:"memberCount"`
	}
	if err := json.Unmarshal(raw, &added); err != nil || !reflect.DeepEqual(added.IDs, expected) || added.Count != 51 || q > 10 || trips != 1 {
		t.Fatalf("add count=%d SQL=%d Redis=%d err=%v ids=%v", added.Count, q, trips, err, added.IDs)
	}
	checkEvents(ownerGroup, "conversation.updated", nil)
	var audit []byte
	if err := db.QueryRow(ctx, `SELECT details FROM group_admin_audit WHERE conversation_id=$1 AND action='member.added'`, ownerGroup).Scan(&audit); err != nil {
		t.Fatal(err)
	}
	var a struct {
		IDs []int64 `json:"userIds"`
	}
	if json.Unmarshal(audit, &a) != nil || !reflect.DeepEqual(a.IDs, expected) {
		t.Fatal("audit order changed")
	}
	raw, _, _ = call(s.addGroupMembers, ownerGroup, invite([]string{names[1], names[1]}), 200)
	if json.Unmarshal(raw, &added) != nil || len(added.IDs) != 0 || added.IDs == nil || added.Count != 51 {
		t.Fatalf("repeat invite %s", raw)
	}
	checkEvents(ownerGroup, "conversation.updated", nil)
	if err := db.QueryRow(ctx, `SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='member.added'`, ownerGroup).Scan(&count); err != nil || count != 1 {
		t.Fatal("duplicate invite created audit")
	}
	// A batch of accepted friendships must retain the original row locks until commit.
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)
	allowed, err := groupInvitationEligibility(ctx, tx, ids[0], []int64{ids[2], ids[1]})
	if err != nil || !allowed[ids[1]] || !allowed[ids[2]] {
		t.Fatal("eligible batch failed")
	}
	other, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer other.Rollback(ctx)
	if _, err := other.Exec(ctx, `SET LOCAL lock_timeout='100ms'`); err != nil {
		t.Fatal(err)
	}
	_, err = other.Exec(ctx, `DELETE FROM friend_connections WHERE user_low=$1 AND user_high=$2`, ids[0], ids[1])
	pgErr, ok := err.(*pgconn.PgError)
	if !ok || pgErr.Code != "55P03" {
		t.Fatalf("friendship lock not retained: %v", err)
	}
	_ = other.Rollback(ctx)
	_ = tx.Rollback(ctx)
	exec(`DELETE FROM friend_connections WHERE user_low=$1 AND user_high=$2`, ids[0], ids[1])
}
