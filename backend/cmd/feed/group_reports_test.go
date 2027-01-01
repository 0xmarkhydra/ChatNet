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

func TestGroupReportModerationIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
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
	const secret = "group-moderation-fixture"
	var ids [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("gm_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign(secret, ids[i], name, name)
		if e != nil {
			t.Fatal(e)
		}
	}
	defer beginReportRateFixture(t, ctx, rdb, ids[:])()
	var room int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_description,group_visibility,group_avatar_ref) VALUES('group','Original group',$1,'Original details','public','fixture-avatar') RETURNING id", ids[0]).Scan(&room); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'admin')", room, ids[0], ids[1])
	exec("INSERT INTO feed_moderators(user_id) VALUES($1),($2),($3)", ids[0], ids[1], ids[3])
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"POST /api/feed/reports": s.reportFeed, "GET /api/feed/moderation/reports": s.listModerationReports, "PATCH /api/feed/moderation/reports/{id}": s.reviewModerationReport} {
		mux.Handle(pattern, authx.Middleware(secret, h))
	}
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("actor%d %s %s got%d want%d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	groupState := func(id int64) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'group',(SELECT to_jsonb(c) FROM conversations c WHERE id=$1),
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1),
 'reports',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY id),'[]') FROM feed_reports r WHERE target_type='community' AND target_id=$1))::text`, id).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	groupMetadata := func(id int64) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object('group',(SELECT to_jsonb(c)-ARRAY['group_visibility','version'] FROM conversations c WHERE id=$1),'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1))::text`, id).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	withCommitFault := func(id int64, change, predicate string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("group_report_commit_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture group report commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON feed_reports DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON feed_reports")
		attempt()
	}
	var independent int64
	if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_visibility) VALUES('group','Independent fixture',$1,'public') RETURNING id", ids[0]).Scan(&independent); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", independent)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", independent, ids[0])
	body := fmt.Sprintf(`{"targetType":"community","targetId":%d,"reason":"Independent fixture report"}`, independent)
	before := groupState(independent)
	withCommitFault(independent, "INSERT", fmt.Sprintf("NEW.target_type='community' AND NEW.target_id=%d", independent), func() {
		req(2, "POST", "/api/feed/reports", body, 503)
		if groupState(independent) != before {
			t.Fatal("failed group report created a partial row")
		}
	})
	req(2, "POST", "/api/feed/reports", body, 201)
	var independentReport int64
	if err := db.QueryRow(ctx, "SELECT id FROM feed_reports WHERE reporter_id=$1 AND target_type='community' AND target_id=$2 AND status='pending'", ids[2], independent).Scan(&independentReport); err != nil {
		t.Fatal(err)
	}
	otherState := groupState(independent)
	req(2, "POST", "/api/feed/reports", body, 201)
	if groupState(independent) != otherState {
		t.Fatal("duplicate group report changed evidence")
	}
	var result string
	if e = db.QueryRow(ctx, "SELECT report_chat_group($1,$2,$3,$4)", ids[2], room, "Original reason", "Reporter details").Scan(&result); e != nil || result != "created" {
		t.Fatal("report", result, e)
	}
	var reportID int64
	if e = db.QueryRow(ctx, "SELECT id FROM feed_reports WHERE reporter_id=$1 AND target_id=$2 AND target_type='community'", ids[2], room).Scan(&reportID); e != nil {
		t.Fatal(e)
	}
	exec("UPDATE conversations SET name='Changed group',group_description='Changed details',group_avatar_ref='new-avatar' WHERE id=$1", room)
	req(2, "POST", "/api/feed/reports", fmt.Sprintf(`{"targetType":"community","targetId":%d,"reason":"Legacy retry"}`, room), 201)
	queue := "/api/feed/moderation/reports"
	review := fmt.Sprintf("%s/%d", queue, reportID)
	for _, a := range []int{0, 1} {
		if got := req(a, "GET", queue, "", 200); strings.Contains(got, "Original reason") {
			t.Fatal("group admin saw report", got)
		}
		req(a, "PATCH", review, `{"decision":"dismiss"}`, 404)
	}
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[1])
	if got := req(1, "GET", queue, "", 200); strings.Contains(got, "Original reason") {
		t.Fatal("former admin saw report", got)
	}
	req(1, "PATCH", review, `{"decision":"dismiss"}`, 404)
	req(2, "GET", queue, "", 403)
	var reports []moderationReport
	raw := req(3, "GET", queue, "", 200)
	if json.Unmarshal([]byte(raw), &reports) != nil {
		t.Fatal(raw)
	}
	found := false
	for _, v := range reports {
		if v.ID == reportID {
			found = true
			if v.Reporter != "anonymous" || v.Reason != "Original reason" || v.GroupDetails != "Reporter details" || v.GroupSnapshot == nil || v.GroupSnapshot.Name != "Original group" || v.GroupSnapshot.Description != "Original details" || !v.GroupSnapshot.AvatarSet {
				t.Fatalf("snapshot or anonymity not preserved %+v", v)
			}
		}
	}
	if !found || strings.Contains(raw, "fixture-avatar") || strings.Contains(raw, "adminIds") {
		t.Fatal("snapshot missing or internal refs leaked", raw)
	}
	// A previously eligible moderator becomes an admin after the report
	// snapshot; the current role must disqualify them as well.
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'admin')", room, ids[3])
	before = groupState(room)
	if got := req(3, "GET", queue, "", 200); strings.Contains(got, "Original reason") {
		t.Fatal("current admin saw group report")
	}
	req(3, "PATCH", review, `{"decision":"remove"}`, 404)
	if groupState(room) != before || groupState(independent) != otherState {
		t.Fatal("ineligible moderator changed reports")
	}
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[3])
	before = groupState(room)
	metadata := groupMetadata(room)
	var originalVersion int64
	if err := db.QueryRow(ctx, "SELECT version FROM conversations WHERE id=$1", room).Scan(&originalVersion); err != nil {
		t.Fatal(err)
	}
	reportEvidence := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, "SELECT (to_jsonb(r)-'status'-'reviewed_by'-'reviewed_at')::text FROM feed_reports r WHERE id=$1", reportID).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	evidence := reportEvidence()

	queueBefore := req(3, "GET", queue, "", 200)
	withCommitFault(room, "UPDATE", fmt.Sprintf("NEW.target_type='community' AND NEW.target_id=%d AND NEW.status='removed'", room), func() {
		body := req(3, "PATCH", review, `{"decision":"remove"}`, 500)
		if !strings.Contains(body, "cannot save moderation decision") || groupState(room) != before || groupState(independent) != otherState || req(3, "GET", queue, "", 200) != queueBefore {
			t.Fatal("failed delist changed group or report queue")
		}
	})
	req(3, "PATCH", review, `{"decision":"remove"}`, 200)
	var visibility string
	if e = db.QueryRow(ctx, "SELECT group_visibility FROM conversations WHERE id=$1", room).Scan(&visibility); e != nil || visibility != "private" {
		t.Fatal(visibility, e)
	}
	if groupMetadata(room) != metadata || groupState(independent) != otherState || reportEvidence() != evidence {
		t.Fatal("successful delist altered unrelated data")
	}
	var updatedVersion int64
	if err := db.QueryRow(ctx, "SELECT version FROM conversations WHERE id=$1", room).Scan(&updatedVersion); err != nil || updatedVersion != originalVersion+1 {
		t.Fatal("group visibility change must advance the entity version exactly once", err)
	}
	var resolved string
	if err := db.QueryRow(ctx, "SELECT status FROM feed_reports WHERE id=$1 AND reviewed_by=$2 AND reviewed_at IS NOT NULL", reportID, ids[3]).Scan(&resolved); err != nil || resolved != "removed" {
		t.Fatal("report not resolved", err)
	}
	after := groupState(room)
	req(3, "PATCH", review, `{"decision":"remove"}`, 409)
	if groupState(room) != after {
		t.Fatal("duplicate review changed report or group")
	}
	req(2, "POST", "/api/feed/reports", fmt.Sprintf(`{"targetType":"community","targetId":%d,"reason":"After delist"}`, room), 404)
}

// Each report fixture owns its synthetic actor IDs. Keep the real hourly limit
// active throughout the test, including repeated submissions.
func beginReportRateFixture(t *testing.T, ctx context.Context, rdb *redis.Client, ids []int64) func() {
	t.Helper()
	keys := func(start, end int64) []string {
		var result []string
		for bucket := start; bucket <= end; bucket++ {
			for _, uid := range ids {
				result = append(result, fmt.Sprintf("chatnet:rate:feed:report:%d:%d", bucket, uid))
			}
		}
		return result
	}
	start := time.Now().Unix() / 3600
	if n, err := rdb.Exists(ctx, keys(start, start)...).Result(); err != nil || n != 0 {
		t.Fatal("report fixture rate keys occupied", err)
	}
	return func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(start, time.Now().Unix()/3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("report fixture rate keys remain", err)
		}
	}
}
