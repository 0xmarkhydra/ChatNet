package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestMessageReportModerationIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var ids [4]int64
	var tokens [4]string
	for i := range ids {
		name := fmt.Sprintf("mrm_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("mod-report", ids[i], name, name)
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
	exec("INSERT INTO feed_moderators(user_id) VALUES($1),($2)", ids[1], ids[2])
	var room, target int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", ids[1]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	if err = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'edited source') RETURNING id", room, ids[1]).Scan(&target); err != nil {
		t.Fatal(err)
	}
	// Real durable artifacts on the target and a different message in the
	// same conversation. Only the selected message may be recalled.
	var independent int64
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'independent source') RETURNING id", room, ids[1]).Scan(&independent); err != nil {
		t.Fatal(err)
	}
	exec("UPDATE messages SET edited_at=NOW() WHERE id=$1", target)
	for _, mid := range []int64{target, independent} {
		exec("INSERT INTO message_pins(message_id,pinned_by) VALUES($1,$2)", mid, ids[1])
		exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,$2,'fixture.pdf','application/pdf',7,'file',0)", mid, fmt.Sprintf("s3://fixture/chatnet/chat/%d/fixture-%d.pdf", ids[1], mid))
		exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','fixture translation','fixture','fixture')", mid)
	}
	report := func(actor int, encrypted bool, target int64, snapshot string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO message_reports(reporter_id,reported_user_id,conversation_id,target_id,encrypted,consent,reason,snapshot)
 VALUES($1,$2,$3,$4,$5,$5,'fixture report',$6) RETURNING id`, ids[actor], ids[1], room, target, encrypted, snapshot).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	first := report(0, false, target, "snapshot original")
	second := report(3, false, target, "second snapshot")
	enc := report(0, true, target, "consented body")
	messageState := func(mid int64) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'message',(SELECT to_jsonb(m) FROM messages m WHERE id=$1),
 'pins',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY message_id),'[]') FROM message_pins p WHERE message_id=$1),
 'attachments',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM message_attachments a WHERE message_id=$1),
 'translations',(SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY target_language),'[]') FROM message_translations t WHERE message_id=$1))::text`, mid).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	reportState := func(id int64) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, "SELECT to_jsonb(r)::text FROM message_reports r WHERE id=$1", id).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	snapshot := func() string {
		return messageState(target) + messageState(independent) + reportState(first) + reportState(second) + reportState(enc)
	}
	withCommitFault := func(id int64, status string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("message_report_commit_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture report commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON message_reports DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.status='%s') EXECUTE FUNCTION %s()", name, id, status, name))
		defer exec("DROP TRIGGER " + name + " ON message_reports")
		attempt()
	}

	s := &server{db: db}
	mux := http.NewServeMux()
	const base = "/api/feed/moderation/reports"
	mux.Handle("GET "+base, authx.Middleware("mod-report", http.HandlerFunc(s.listModerationReports)))
	mux.Handle("PATCH "+base+"/{id}", authx.Middleware("mod-report", http.HandlerFunc(s.reviewModerationReport)))
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	list := func(actor int, path string) map[int64]moderationReport {
		t.Helper()
		var items []moderationReport
		if err := json.Unmarshal(call(actor, "GET", path, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		out := map[int64]moderationReport{}
		for _, v := range items {
			out[v.ID] = v
		}
		return out
	}
	path := func(id int64) string { return fmt.Sprintf("%s/%d", base, id) }
	call(0, "GET", base, "", 403)
	call(0, "PATCH", path(first), `{"decision":"remove"}`, 403)
	own := list(1, base)
	if _, ok := own[first]; ok {
		t.Fatal("accused moderator sees own report")
	}
	call(1, "PATCH", path(first), `{"decision":"dismiss"}`, 404)
	p := list(2, base)
	f := p[first]
	if f.TargetType != "message" || f.Snapshot == nil || *f.Snapshot != "snapshot original" || f.Reporter != "anonymous" || p[enc].Encrypted != true {
		t.Fatalf("moderation snapshots %+v", p)
	}
	if got := list(2, base+fmt.Sprintf("?before=%d&limit=1", enc)); len(got) != 1 || got[second].ID != second {
		t.Fatalf("queue pagination %+v", got)
	}
	before := snapshot()
	call(2, "PATCH", path(enc), `{"decision":"remove"}`, 409)
	if snapshot() != before {
		t.Fatal("encrypted recall rejection changed data")
	}
	withCommitFault(enc, "dismissed", func() {
		body := call(2, "PATCH", path(enc), `{"decision":"dismiss"}`, 500)
		if !strings.Contains(string(body), "cannot save moderation decision") || snapshot() != before || !reflect.DeepEqual(list(2, base), p) {
			t.Fatal("failed encrypted dismissal changed report or message")
		}
	})
	targetBefore, otherBefore := messageState(target), messageState(independent)
	firstBefore, secondBefore := reportState(first), reportState(second)
	call(2, "PATCH", path(enc), `{"decision":"dismiss"}`, 200)
	if messageState(target) != targetBefore || messageState(independent) != otherBefore || reportState(first) != firstBefore || reportState(second) != secondBefore {
		t.Fatal("encrypted dismissal mutated plain report or content")
	}
	if item := list(2, base+"?status=dismissed")[enc]; item.Status != "dismissed" || item.Snapshot == nil || *item.Snapshot != "consented body" {
		t.Fatal("encrypted dismissal lost consented evidence")
	}

	encryptedState := reportState(enc)
	otherState := messageState(independent)
	before = snapshot()
	pending := list(2, base)
	// Fail the second duplicate report update at COMMIT, after deleting
	// pins, attachments and translations of the reported message.
	withCommitFault(second, "removed", func() {
		body := call(2, "PATCH", path(first), `{"decision":"remove"}`, 500)
		if !strings.Contains(string(body), "cannot save moderation decision") || snapshot() != before || !reflect.DeepEqual(list(2, base), pending) {
			t.Fatal("failed review changed target artifacts or reports")
		}
	})
	call(2, "PATCH", path(first), `{"decision":"remove"}`, 200)
	var pins, attachments, translations int
	var edited *time.Time
	if err := db.QueryRow(ctx, `SELECT edited_at,(SELECT count(*) FROM message_pins WHERE message_id=$1),(SELECT count(*) FROM message_attachments WHERE message_id=$1),(SELECT count(*) FROM message_translations WHERE message_id=$1) FROM messages WHERE id=$1`, target).Scan(&edited, &pins, &attachments, &translations); err != nil || edited != nil || pins != 0 || attachments != 0 || translations != 0 {
		t.Fatal("target artifact cleanup incomplete", err)
	}
	if messageState(independent) != otherState || reportState(enc) != encryptedState {
		t.Fatal("review altered unrelated message or encrypted report")
	}

	var deleted bool
	var text string
	if err = db.QueryRow(ctx, "SELECT deleted_at IS NOT NULL,text FROM messages WHERE id=$1", target).Scan(&deleted, &text); err != nil || !deleted || text != "" {
		t.Fatalf("remove %v %q %v", deleted, text, err)
	}
	p = list(2, base+"?status=removed")
	if p[first].Snapshot == nil || *p[first].Snapshot != "snapshot original" || p[second].Status != "removed" {
		t.Fatalf("resolved %+v", p)
	}
	if p[second].Snapshot == nil || *p[second].Snapshot != "second snapshot" {
		t.Fatal("duplicate evidence changed")
	}
	after := snapshot()
	call(2, "PATCH", path(second), `{"decision":"remove"}`, 409)
	if snapshot() != after {
		t.Fatal("duplicate review changed persistent state")
	}
}
