package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

func TestStoryReplyCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
	t.Setenv("CHATNET_E2EE_AUTO_DEFAULT", "0")
	const secret = "story-reply-recovery-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	owner, viewer := f.users[0], f.users[1]
	for i, user := range []int64{owner, viewer, f.users[2], f.users[3], viewer} {
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", user, sid)
		var err error
		f.tokens[i], err = authx.Sign(secret, user, "fixture", "fixture", sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec("UPDATE users SET who_can_message='everyone' WHERE id=$1", owner)
	var room, story, alternate int64
	if err := f.db.QueryRow(f.ctx, "INSERT INTO conversations(type,created_by,direct_key) VALUES('direct',$1,$2) RETURNING id", owner, fmt.Sprintf("%d:%d", owner, viewer)).Scan(&room); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err := f.db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room); err != nil {
			t.Error(err)
		}
	})
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", room, owner, viewer)
	exec("INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2),($1,$3)", room, owner, viewer)
	const storyText = "private story fixture source text"
	for _, id := range []*int64{&story, &alternate} {
		if err := f.db.QueryRow(f.ctx, "INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text',$2,'berry') RETURNING id", owner, storyText).Scan(id); err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret}
	f.mux = http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"POST /api/conversations/{id}/messages": s.createMessage,
		"GET /api/conversations/{id}/messages":  s.listMessages,
	} {
		f.mux.Handle(route, authx.SessionMiddleware(secret, f.db, h))
	}
	path := fmt.Sprintf("/api/conversations/%d/messages", room)
	payload := func(ref int64, key string) string {
		return fmt.Sprintf(`{"text":"Xin chào 🌍","clientId":%q,"replyToStoryId":%d}`, key, ref)
	}
	const key = "story-reply-commit-fixture"
	body := payload(story, key)
	var channels [4]<-chan *redis.Message
	for i := range channels {
		sub := f.rdb.Subscribe(f.ctx, userChannel(f.users[i]))
		defer sub.Close()
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	events := func(messageID int64) {
		t.Helper()
		for i, ch := range channels {
			ctx, cancel := context.WithTimeout(f.ctx, 3*time.Second)
			marker := fmt.Sprintf("story-recovery-%d-%d-%d", room, i, time.Now().UnixNano())
			n, err := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result()
			if err != nil || n < 1 {
				cancel()
				t.Fatal("marker publish failed", err)
			}
			msgs, updates := 0, 0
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
					if json.Unmarshal([]byte(m.Payload), &ev) != nil || ev.ConversationID != room {
						cancel()
						t.Fatal("unexpected event")
					}
					switch ev.Type {
					case "message":
						if ev.Message == nil || ev.Message.ID != messageID || ev.Message.ReplyToStoryID == nil || *ev.Message.ReplyToStoryID != story || strings.Contains(m.Payload, storyText) {
							cancel()
							t.Fatal("incorrect story reply event")
						}
						msgs++
					case "conversation.updated":
						updates++
					default:
						cancel()
						t.Fatalf("unexpected event type %s", ev.Type)
					}
				case <-ctx.Done():
					cancel()
					t.Fatal("marker timed out")
				}
			}
			cancel()
			want := 0
			if messageID > 0 && i < 2 {
				want = 1
			}
			if msgs != want || updates != want {
				t.Fatalf("actor %d messages=%d updates=%d want=%d", i, msgs, updates, want)
			}
		}
	}
	snapshot := func() string {
		t.Helper()
		var v string
		if err := f.db.QueryRow(f.ctx, `SELECT jsonb_build_object(
		'messages',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]') FROM messages m WHERE conversation_id=$1),
		'archives',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY user_id),'[]') FROM conversation_archives a WHERE conversation_id=$1),
		'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1),
		'files',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY a.id),'[]') FROM message_attachments a JOIN messages m ON m.id=a.message_id WHERE m.conversation_id=$1))::text`, room).Scan(&v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	history := func(actor int) []message {
		t.Helper()
		w := f.request(t, actor, "GET", path, "", 200)
		var v []message
		if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil || strings.Contains(w.Body.String(), storyText) {
			t.Fatal("history leaked source story or bad JSON", err)
		}
		return v
	}
	fault := func(table, op, predicate string) {
		t.Helper()
		before := snapshot()
		ident := pgx.Identifier{fmt.Sprintf("story_reply_fault_%d", room)}.Sanitize()
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture story reply commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, op, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		w := f.request(t, 1, "POST", path, body, 500)
		if strings.Contains(w.Body.String(), key) || snapshot() != before {
			t.Fatal("failed story reply exposed receipt or mutated data")
		}
		for _, a := range []int{0, 1, 4} {
			if len(history(a)) != 0 {
				t.Fatal("failed message in history")
			}
		}
		events(0)
	}
	fault("messages", "INSERT", fmt.Sprintf("NEW.conversation_id=%d AND NEW.reply_to_story_id=%d", room, story))
	// A failed send has no receipt. Changing privacy before retry must therefore be honored.
	exec("INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", owner, viewer)
	before := snapshot()
	f.request(t, 4, "POST", path, body, 404)
	if snapshot() != before {
		t.Fatal("failed receipt bypassed changed privacy")
	}
	events(0)
	exec("DELETE FROM story_hidden_viewers WHERE owner_id=$1 AND viewer_id=$2", owner, viewer)
	fault("conversation_archives", "DELETE", fmt.Sprintf("OLD.conversation_id=%d AND OLD.user_id=%d", room, owner))
	w := f.request(t, 4, "POST", path, body, 201)
	var m message
	if err := json.Unmarshal(w.Body.Bytes(), &m); err != nil || m.ID == 0 || m.ReplyToStoryID == nil || *m.ReplyToStoryID != story || m.ClientID != key || m.Text != "Xin chào 🌍" || strings.Contains(w.Body.String(), storyText) {
		t.Fatal("invalid successful receipt", err)
	}
	events(m.ID)
	f.count(t, 1, "SELECT count(*) FROM messages WHERE conversation_id=$1 AND user_id=$2 AND reply_to_story_id=$3 AND client_id=$4 AND request_fingerprint IS NOT NULL", room, viewer, story, key)
	f.count(t, 0, "SELECT count(*) FROM conversation_archives WHERE conversation_id=$1", room)
	before = snapshot()
	exec("INSERT INTO story_hidden_viewers(owner_id,viewer_id) VALUES($1,$2)", owner, viewer)
	// A committed receipt remains replayable without creating another message or exposing source content.
	var replay message
	w = f.request(t, 1, "POST", path, body, 200)
	if err := json.Unmarshal(w.Body.Bytes(), &replay); err != nil || replay.ID != m.ID || replay.ReplyToStoryID == nil || *replay.ReplyToStoryID != story || strings.Contains(w.Body.String(), storyText) {
		t.Fatal("incorrect committed replay", err)
	}
	f.request(t, 4, "POST", path, payload(story, "new-hidden-reply"), 404)
	f.request(t, 4, "POST", path, payload(alternate, key), 409)
	f.request(t, 2, "POST", path, body, 403)
	events(0)
	for _, a := range []int{0, 1, 4} {
		h := history(a)
		if len(h) != 1 || h[0].ID != m.ID || h[0].ReplyToStoryID == nil || *h[0].ReplyToStoryID != story {
			t.Fatal("committed history lost reference")
		}
	}
	if snapshot() != before {
		t.Fatal("retry or denied access modified committed history")
	}
	if err := database.Migrate(f.ctx, f.db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before {
		t.Fatal("migration replay changed story reply rows")
	}
}
