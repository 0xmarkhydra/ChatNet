package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestContactCardsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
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
	var ids [4]int64
	var tokens [4]string
	var names [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("card_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("card-test", ids[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	const phone = "+84900000095"
	ref := fmt.Sprintf("s3://fixture/chatnet/profile/%d/avatar.png", ids[2])
	exec("UPDATE users SET phone_e164=$2,avatar_ref=$3,searchable_by_phone=FALSE,searchable_by_email=FALSE WHERE id=$1", ids[2], phone, ref)
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','card fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
	var gets atomic.Int32
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" || !strings.HasSuffix(r.URL.Path, fmt.Sprintf("/profile/%d/avatar.png", ids[2])) {
			t.Error("unexpected avatar lookup")
			w.WriteHeader(404)
			return
		}
		gets.Add(1)
		w.Header().Set("Content-Type", "image/png")
		w.Write([]byte("synthetic image"))
	}))
	defer provider.Close()
	t.Setenv("S3_ENDPOINT", provider.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	s := &server{db: db, redis: rdb, storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{"POST /api/conversations/{id}/contact-cards": s.createContactCard, "GET /api/messages/{id}/contact-card": s.getContactCard, "GET /api/messages/{id}/contact-card/avatar": s.getContactCardAvatar, "GET /api/conversations/{id}/messages": s.listMessages} {
		mux.Handle(route, authx.Middleware("card-test", h))
	}
	call := func(actor int, method, path, body string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, code, w.Body.String())
		}
		raw := w.Body.Bytes()
		if strings.Contains(string(raw), phone) || strings.Contains(string(raw), "@example.invalid") || strings.Contains(string(raw), "s3://") || strings.Contains(string(raw), `"phone"`) || strings.Contains(string(raw), `"email"`) {
			t.Fatal("private identity exposed", string(raw))
		}
		return raw
	}
	base := fmt.Sprintf("/api/conversations/%d/contact-cards", room)
	input := fmt.Sprintf(`{"userId":%d,"clientId":"card"}`, ids[2])
	call(3, "POST", base, input, 403)
	call(0, "POST", base, `{"userId":9223372036854775807,"clientId":"missing"}`, 404)
	call(0, "POST", base, fmt.Sprintf(`{"userId":%d,"clientId":"invalid","phone":"x"}`, ids[2]), 400)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[2], ids[0])
	call(0, "POST", base, input, 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[2], ids[0])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2])
	call(0, "POST", base, input, 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[2])
	// A failed structured payload commit must not publish a partial card,
	// clear the recipient's archive, or consume its idempotency key.
	exec("INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2)", room, ids[1])
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
			'messages',(SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id) FROM messages m WHERE conversation_id=$1),
			'payloads',(SELECT jsonb_agg(to_jsonb(d) ORDER BY d.message_id) FROM message_structured_data d JOIN messages m ON m.id=d.message_id WHERE m.conversation_id=$1),
			'archives',(SELECT jsonb_agg(to_jsonb(a) ORDER BY user_id) FROM conversation_archives a WHERE conversation_id=$1),
			'members',(SELECT jsonb_agg(to_jsonb(m) ORDER BY user_id) FROM conversation_members m WHERE conversation_id=$1))::text`, room).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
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
	checkEvents := func(messageID int64) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "card-fixture-" + uuid.NewString()
		if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
			t.Fatal("card fixture barrier failed", e)
		}
		counts := map[string]int{}
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if m.Channel == channels[0] && m.Payload == marker {
				break
			}
			var event realtimeEvent
			if messageID == 0 || json.Unmarshal([]byte(m.Payload), &event) != nil || event.ConversationID != room || m.Channel != channels[0] && m.Channel != channels[1] {
				t.Fatal("unexpected contact card event")
			}
			switch event.Type {
			case "message":
				if event.Message == nil || event.Message.ID != messageID || event.Message.Kind != "contact_card" {
					t.Fatal("wrong contact card event payload")
				}
			case "conversation.updated":
				if m.Channel != channels[1] {
					t.Fatal("archive event reached wrong member")
				}
			default:
				t.Fatal("unexpected contact card event type")
			}
			counts[m.Channel+":"+event.Type]++
		}
		if messageID != 0 && (len(counts) != 3 || counts[channels[0]+":message"] != 1 || counts[channels[1]+":message"] != 1 || counts[channels[1]+":conversation.updated"] != 1) {
			t.Fatal("missing or duplicate contact card events", counts)
		}
	}
	before := snapshot()
	func() {
		name := fmt.Sprintf("fixture_card_commit_%d", room)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture card commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON message_structured_data DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN ((NEW.payload->>'userId')::bigint=%d) EXECUTE FUNCTION %s()", name, ids[2], name))
		defer exec("DROP TRIGGER " + name + " ON message_structured_data")
		call(0, "POST", base, input, 503)
		if snapshot() != before {
			t.Fatal("failed card commit changed durable state")
		}
		checkEvents(0)
	}()
	var msg, repeat message
	if err = json.Unmarshal(call(0, "POST", base, input, 201), &msg); err != nil || msg.Kind != "contact_card" || msg.ID == 0 {
		t.Fatal(msg, err)
	}
	checkEvents(msg.ID)
	var archiveCount int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM conversation_archives WHERE conversation_id=$1 AND user_id=$2", room, ids[1]).Scan(&archiveCount); err != nil || archiveCount != 0 {
		t.Fatal("successful card did not unarchive recipient", err)
	}
	committed := snapshot()
	if err = json.Unmarshal(call(0, "POST", base, input, 200), &repeat); err != nil || repeat.ID != msg.ID {
		t.Fatal("retry duplicated", repeat, err)
	}
	call(0, "POST", base, fmt.Sprintf(`{"userId":%d,"clientId":"card"}`, ids[1]), 409)
	checkEvents(0)
	if snapshot() != committed {
		t.Fatal("card replay or conflict changed committed state")
	}
	var payload []byte
	if err = db.QueryRow(ctx, "SELECT payload FROM message_structured_data WHERE message_id=$1", msg.ID).Scan(&payload); err != nil {
		t.Fatal(err)
	}
	var p map[string]int64
	if err = json.Unmarshal(payload, &p); err != nil || len(p) != 1 || p["userId"] != ids[2] {
		t.Fatal("payload stored private data", p, err)
	}
	path := fmt.Sprintf("/api/messages/%d/contact-card", msg.ID)
	read := func(actor int) contactCardState {
		t.Helper()
		var x contactCardState
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &x); e != nil {
			t.Fatal(e)
		}
		return x
	}
	x := read(1)
	if !x.Available || x.UserID == nil || *x.UserID != ids[2] || x.DisplayName == nil || *x.DisplayName != names[2] || !x.AvatarSet || x.AvatarURL != path+"/avatar" {
		t.Fatal(x)
	}
	if string(call(1, "GET", x.AvatarURL, "", 200)) != "synthetic image" {
		t.Fatal("avatar missing")
	}
	call(3, "GET", path, "", 404)
	call(3, "GET", path+"/avatar", "", 404)
	exec("UPDATE users SET display_name='New fixture name' WHERE id=$1", ids[2])
	if x = read(1); x.DisplayName == nil || *x.DisplayName != "New fixture name" {
		t.Fatal("stale card name", x)
	}
	t.Run("profile_rename_and_avatar_lifecycle", func(t *testing.T) {
		username := names[2] + "_updated"
		removedAt := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
		restoredAt := removedAt.Add(time.Second)
		exec("UPDATE users SET username=$2,avatar_ref='',profile_updated_at=$3 WHERE id=$1", ids[2], username, removedAt)
		for _, actor := range []int{0, 1} {
			got := read(actor)
			if !got.Available || got.MessageID != msg.ID || got.UserID == nil || *got.UserID != ids[2] ||
				got.Username == nil || *got.Username != username || got.DisplayName == nil || *got.DisplayName != "New fixture name" ||
				got.AvatarSet || got.AvatarURL != "" || got.UpdatedAt == nil || !got.UpdatedAt.Equal(removedAt) {
				t.Fatal("contact card did not reflect renamed profile and removed avatar", got)
			}
		}
		call(1, "GET", path+"/avatar", "", 404)
		if gets.Load() != 1 {
			t.Fatal("removed avatar reached mock storage")
		}
		exec("UPDATE users SET avatar_ref=$2,profile_updated_at=$3 WHERE id=$1", ids[2], ref, restoredAt)
		for _, actor := range []int{0, 1} {
			got := read(actor)
			if !got.Available || got.Username == nil || *got.Username != username || !got.AvatarSet || got.AvatarURL != path+"/avatar" ||
				got.UpdatedAt == nil || !got.UpdatedAt.Equal(restoredAt) {
				t.Fatal("contact card did not reflect restored avatar", got)
			}
		}
		if string(call(0, "GET", path+"/avatar", "", 200)) != "synthetic image" || gets.Load() != 2 {
			t.Fatal("restored avatar not served")
		}
		if snapshot() != committed {
			t.Fatal("profile reads changed stored card or conversation")
		}
		checkEvents(0)
	})
	for _, pair := range [][2]int64{{ids[2], ids[1]}, {ids[1], ids[2]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		x = read(1)
		if x.Available || x.UserID != nil || x.Username != nil || x.DisplayName != nil || x.AvatarURL != "" {
			t.Fatal("blocked identity visible", x)
		}
		call(1, "GET", path+"/avatar", "", 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	if gets.Load() != 2 {
		t.Fatal("denied avatar reached storage")
	}
	// Card remains, but target disappearance cannot expose old name/photo.
	exec("DELETE FROM users WHERE id=$1", ids[2])
	if x = read(1); x.Available || x.UserID != nil || x.DisplayName != nil || x.AvatarURL != "" {
		t.Fatal("deleted target exposed", x)
	}
	call(1, "GET", path+"/avatar", "", 404)
	list := call(1, "GET", fmt.Sprintf("/api/conversations/%d/messages", room), "", 200)
	if !strings.Contains(string(list), "contact_card") || strings.Contains(string(list), "New fixture name") {
		t.Fatal("generic history leaked target", string(list))
	}
}
