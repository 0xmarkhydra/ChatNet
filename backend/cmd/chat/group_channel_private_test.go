package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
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

func TestPrivateGroupChannelsIntegration(t *testing.T) {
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
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.MigrateScheduledMessages(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "private-channel-fixture"
	var ids [4]int64
	var tokens [5]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(id int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	for i := range ids {
		name := fmt.Sprintf("pc_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i] = session(ids[i], name)
		if i == 1 {
			tokens[4] = session(ids[i], name)
		}
	}
	var room int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Private channel fixture',$1) RETURNING id", ids[0]).Scan(&room); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "member", "admin"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{
		"GET /api/conversations/{id}/channels": s.listGroupChannels, "POST /api/conversations/{id}/channels": s.createGroupChannel,
		"PATCH /api/conversations/{id}/channels/{channelId}":                   s.updateGroupChannel,
		"GET /api/conversations/{id}/channels/{channelId}/members":             s.listPrivateChannelMembers,
		"PUT /api/conversations/{id}/channels/{channelId}/members/{userId}":    s.changePrivateChannelMember,
		"DELETE /api/conversations/{id}/channels/{channelId}/members/{userId}": s.changePrivateChannelMember,
		"GET /api/conversations/{id}/channels/{channelId}/notifications":       s.getChannelNotifications,
		"PUT /api/conversations/{id}/channels/{channelId}/notifications":       s.putChannelNotifications,
		"GET /api/conversations/{id}/channels/{channelId}/avatar":              s.channelAvatarCapability,
		"POST /api/conversations/{id}/channel-read":                            s.markGroupChannelRead,
		"GET /api/conversations/{id}/messages":                                 s.listMessages, "POST /api/conversations/{id}/messages": s.createMessage,
		"GET /api/conversations/{id}/shared": s.listSharedContent, "GET /api/conversations/{id}/shared/stats": s.sharedContentStats,
		"GET /api/conversations/{id}/pins": s.listPinnedMessages, "PUT /api/messages/{id}/pin": s.setMessagePin,
		"GET /api/messages/{id}/reactions": s.listMessageReactionUsers, "POST /api/messages/{id}/reactions": s.toggleMessageReaction,
		"POST /api/messages/{id}/report": s.reportMessage, "GET /api/search/quick": s.quickChatSearch,
		"GET /api/conversations": s.listConversations, "GET /api/conversations/unread": s.unreadSummary,
		"GET /api/conversations/{id}/admin-audit": s.listGroupAudit, "GET /api/messages/{id}/location": s.getLocation,
		"GET /api/messages/{id}/contact": s.getContactCard, "GET /api/messages/{id}/trip": s.getTripCard,
		"GET /api/conversations/{id}/scheduled-messages": s.listScheduledMessages, "POST /api/conversations/{id}/scheduled-messages": s.scheduleMessage,
	} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
	}
	mux.Handle("POST /api/conversations/{id}/typing", authx.SessionMiddleware(secret, db, http.HandlerFunc(s.sendTyping)))
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%d %s %s got %d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	base := fmt.Sprintf("/api/conversations/%d", room)
	var channel, public groupChannel
	if e = json.Unmarshal([]byte(req(0, "POST", base+"/channels", fmt.Sprintf(`{"name":"private-fixture","private":true,"memberIds":[%d],"notifyGroup":false}`, ids[1]), 201)), &channel); e != nil || !channel.Private || !channel.OwnerAlwaysVisible {
		t.Fatal("private channel", channel, e)
	}
	if e = json.Unmarshal([]byte(req(0, "POST", base+"/channels", `{"name":"private-fixture"}`, 201)), &public); e != nil || public.Private {
		t.Fatal("legacy public", public, e)
	}
	ch := fmt.Sprintf("%s/channels/%d", base, channel.ID)
	query := fmt.Sprintf("?channelId=%d", channel.ID)
	req(0, "PATCH", fmt.Sprintf("%s/channels/%d", base, public.ID), `{"name":"public","private":true}`, 400)
	req(0, "PATCH", fmt.Sprintf("%s/channels/%d", base, public.ID), `{"name":"legacy public"}`, 200)
	if got := req(2, "GET", "/api/conversations", "", 200); strings.Contains(got, "private-fixture") {
		t.Fatal("private name leaked in conversation list", got)
	}
	req(2, "GET", ch+"/members", "", 404)
	req(2, "GET", ch+"/notifications", "", 404)
	req(2, "GET", ch+"/avatar", "", 404)
	req(2, "PATCH", ch, `{"name":"guess"}`, 404)
	req(2, "PUT", fmt.Sprintf("%s/members/%d", ch, ids[2]), "", 404)
	body := req(1, "GET", base+"/channels", "", 200)
	if !strings.Contains(body, fmt.Sprintf(`"id":%d`, channel.ID)) {
		t.Fatal("member list", body)
	}
	var list []groupChannel
	if e = json.Unmarshal([]byte(req(2, "GET", base+"/channels", "", 200)), &list); e != nil || len(list) != 2 {
		t.Fatal("excluded channel list", list, e)
	}
	for _, v := range list {
		if v.ID == channel.ID {
			t.Fatal("hidden channel listed")
		}
	}
	req(2, "GET", base+"/messages"+query, "", 404)
	req(2, "POST", base+"/messages", fmt.Sprintf(`{"text":"intrude","channelId":%d}`, channel.ID), 404)
	req(2, "POST", base+"/channel-read", fmt.Sprintf(`{"channelId":%d}`, channel.ID), 404)
	req(2, "GET", base+"/shared"+query, "", 404)
	req(2, "GET", base+"/shared/stats"+query, "", 404)
	paths := [3]string{base + "/channels/0/notifications", fmt.Sprintf("%s/channels/%d/notifications", base, public.ID), ch + "/notifications"}
	channelIDs := [3]int64{0, public.ID, channel.ID}
	views := func() [15]string {
		t.Helper()
		var result [15]string
		for actor := range tokens {
			for j, path := range paths {
				status := 200
				if actor == 3 {
					status = 403
				} else if actor == 2 && j == 2 {
					status = 404
				}
				result[actor*3+j] = req(actor, "GET", path, "", status)
			}
		}
		return result
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY user_id,channel_id),'[]')::text FROM group_channel_notification_preferences n WHERE conversation_id=$1`, room).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	recoverMute := func(j int, operation string, muted bool) {
		t.Helper()
		before, prior := snapshot(), views()
		channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
		sub := rdb.Subscribe(ctx, channels...)
		defer sub.Close()
		for range channels {
			if _, e := sub.Receive(ctx); e != nil {
				t.Fatal(e)
			}
		}
		events := func(want bool) {
			t.Helper()
			marker := "channel-mute-fixture-" + uuid.NewString()
			wait, stop := context.WithTimeout(ctx, 3*time.Second)
			defer stop()
			if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
				t.Fatal("fixture marker", n, e)
			}
			seen := 0
			for {
				m, e := sub.ReceiveMessage(wait)
				if e != nil {
					t.Fatal(e)
				}
				if m.Channel == channels[0] && m.Payload == marker {
					break
				}
				var event realtimeEvent
				if !want || m.Channel != channels[1] || json.Unmarshal([]byte(m.Payload), &event) != nil || event != (realtimeEvent{Type: "conversation.updated", ConversationID: room}) {
					t.Fatal("unexpected channel preference event", m.Channel)
				}
				seen++
			}
			if want && seen != 1 {
				t.Fatal("expected one private preference invalidation", seen)
			}
		}
		payload := fmt.Sprintf(`{"muted":%t}`, muted)
		func() {
			name := fmt.Sprintf("channel_mute_commit_%d", room)
			exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture mute commit failure'; END $$")
			defer exec("DROP FUNCTION " + name + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON group_channel_notification_preferences DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d AND NEW.channel_id=%d) EXECUTE FUNCTION %s()", name, operation, room, ids[1], channelIDs[j], name))
			defer exec("DROP TRIGGER " + name + " ON group_channel_notification_preferences")
			req(1, "PUT", paths[j], payload, 500)
			events(false)
			if snapshot() != before || views() != prior {
				t.Fatal("failed mute changed durable settings or views")
			}
		}()
		req(4, "PUT", paths[j], payload, 200)
		events(true)
		after := views()
		var v channelMuteSetting
		if after[3+j] != after[12+j] || json.Unmarshal([]byte(after[3+j]), &v) != nil || v.Muted != muted {
			t.Fatal("second device mute did not synchronize")
		}
		for i := range after {
			if i != 3+j && i != 12+j && after[i] != prior[i] {
				t.Fatal("mute changed another view", i)
			}
		}
		var count int
		if e := db.QueryRow(ctx, "SELECT count(*) FROM group_channel_notification_preferences WHERE conversation_id=$1 AND user_id=$2 AND channel_id=$3 AND muted=$4", room, ids[1], channelIDs[j], muted).Scan(&count); e != nil || count != 1 {
			t.Fatal("expected one durable mute row", count, e)
		}
	}
	req(2, "PUT", paths[2], `{"muted":true}`, 404)
	req(3, "PUT", paths[0], `{"muted":true}`, 403)
	recoverMute(0, "INSERT", true)
	recoverMute(0, "UPDATE", false)
	recoverMute(1, "INSERT", true)
	recoverMute(2, "INSERT", true)
	if got := s.groupPushRecipients(ctx, room, channel.ID, ids[0], []int64{ids[1], ids[2]}, "fixture"); len(got) != 0 {
		t.Fatal("muted private push", got)
	}
	if got := s.groupPushRecipients(ctx, room, public.ID, ids[0], []int64{ids[1], ids[2]}, "fixture"); len(got) != 1 || got[0] != ids[2] {
		t.Fatal("public push scope", got)
	}
	if got := s.groupPushRecipients(ctx, room, 0, ids[0], []int64{ids[1], ids[2]}, "fixture"); len(got) != 2 || got[0] == got[1] || (got[0] != ids[1] && got[1] != ids[1]) || (got[0] != ids[2] && got[1] != ids[2]) {
		t.Fatal("general push scope", got)
	}
	selected := rdb.Subscribe(ctx, userChannel(ids[1]))
	defer selected.Close()
	excluded := rdb.Subscribe(ctx, userChannel(ids[2]))
	defer excluded.Close()
	if _, e = selected.Receive(ctx); e != nil {
		t.Fatal(e)
	}
	if _, e = excluded.Receive(ctx); e != nil {
		t.Fatal(e)
	}
	req(2, "POST", base+"/typing", fmt.Sprintf(`{"channelId":%d,"activity":"typing"}`, channel.ID), 404)
	req(0, "POST", base+"/typing", fmt.Sprintf(`{"channelId":%d,"activity":"recording"}`, channel.ID), 204)
	if event, e := selected.ReceiveMessage(ctx); e != nil || !strings.Contains(event.Payload, "recording") {
		t.Fatal("authorized typing event", event, e)
	}
	if event, e := excluded.ReceiveTimeout(ctx, 250*time.Millisecond); e == nil {
		t.Fatal("excluded typing event", event)
	}
	const marker = "privateuniquecontent"
	var msg message
	if e = json.Unmarshal([]byte(req(0, "POST", base+"/messages", fmt.Sprintf(`{"text":"%s","channelId":%d}`, marker, channel.ID), 201)), &msg); e != nil || msg.ID <= 0 {
		t.Fatal(msg, e)
	}
	if event, e := selected.ReceiveMessage(ctx); e != nil || !strings.Contains(event.Payload, marker) {
		t.Fatal("authorized event", event, e)
	}
	if event, e := excluded.ReceiveTimeout(ctx, 250*time.Millisecond); e == nil {
		t.Fatal("excluded realtime", event)
	}
	if got := s.groupPushRecipients(ctx, room, channel.ID, ids[0], []int64{ids[1], ids[2]}, marker); len(got) != 0 {
		t.Fatal("muted push after persisted message", got)
	}
	if got := req(4, "GET", base+"/messages"+query, "", 200); !strings.Contains(got, marker) {
		t.Fatal("muted device failed to read persisted message")
	}
	recoverMute(2, "UPDATE", false)
	if got := s.groupPushRecipients(ctx, room, channel.ID, ids[0], []int64{ids[1], ids[2]}, marker); len(got) != 1 || got[0] != ids[1] {
		t.Fatal("push recipients", got)
	}
	mpath := fmt.Sprintf("/api/messages/%d", msg.ID)
	req(0, "PUT", mpath+"/pin", "", 200)
	req(2, "PUT", mpath+"/pin", "", 404)
	req(2, "GET", mpath+"/reactions", "", 404)
	req(2, "POST", mpath+"/reactions", `{"emoji":"👍"}`, 404)
	req(2, "POST", mpath+"/report", `{"reason":"fixture"}`, 404)
	req(2, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, msg.ID), 404)
	req(1, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, msg.ID), 404)
	for _, path := range []string{base + "/pins", "/api/conversations", "/api/search/quick?q=" + marker, base + "/admin-audit"} {
		if got := req(2, "GET", path, "", 200); strings.Contains(got, marker) || strings.Contains(got, fmt.Sprintf(`"messageId":%d`, msg.ID)) {
			t.Fatal("hidden data in", path, got)
		}
	}
	if got := req(1, "GET", base+"/messages"+query, "", 200); !strings.Contains(got, marker) {
		t.Fatal("authorized read", got)
	}
	if got := req(1, "GET", base+"/pins", "", 200); !strings.Contains(got, marker) {
		t.Fatal("authorized pin", got)
	}
	if got := req(2, "GET", "/api/conversations/unread", "", 200); !strings.Contains(got, `"unreadCount":0`) {
		t.Fatal("unread leak", got)
	}
	var attachment int64
	if e = db.QueryRow(ctx, "INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,'fixture','secret.png','image/png',10,'image',0) RETURNING id", msg.ID).Scan(&attachment); e != nil {
		t.Fatal(e)
	}
	ticket, e := url.Parse(s.mediaTicket(ctx, attachment, ids[1]))
	if e != nil {
		t.Fatal(e)
	}
	req(1, "GET", ticket.RequestURI(), "", 503) // authorized, no object store configured
	denied, e := url.Parse(s.mediaTicket(ctx, attachment, ids[2]))
	if e != nil {
		t.Fatal(e)
	}
	req(2, "GET", denied.RequestURI(), "", 404)
	exec("UPDATE group_channels SET avatar_ref='fixture-avatar' WHERE id=$1", channel.ID)
	avatar, e := url.Parse(s.channelAvatarTicket(ctx, channel.ID, ids[1]))
	if e != nil {
		t.Fatal(e)
	}
	req(1, "GET", avatar.RequestURI(), "", 503)
	req(0, "DELETE", fmt.Sprintf("%s/members/%d", ch, ids[1]), "", 204)
	req(1, "GET", base+"/messages"+query, "", 404)
	req(1, "GET", ticket.RequestURI(), "", 404)
	req(1, "GET", avatar.RequestURI(), "", 404)
	req(1, "GET", mpath+"/reactions", "", 404)
	req(0, "PUT", fmt.Sprintf("%s/members/%d", ch, ids[1]), "", 204)
	req(1, "GET", base+"/messages"+query, "", 200)
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[1])
	if s.groupChannelVisible(ctx, room, channel.ID, ids[1]) {
		t.Fatal("left group still allowed")
	}
	req(1, "GET", ticket.RequestURI(), "", 404)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, ids[1])
	req(1, "GET", base+"/messages"+query, "", 404)
	req(0, "GET", base+"/messages"+query, "", 200)
	before := snapshot()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if before != snapshot() {
		t.Fatal("migration replay changed private channel settings")
	}
	req(1, "GET", paths[2], "", 404)
	req(4, "GET", paths[2], "", 404)
	req(0, "GET", paths[2], "", 200)
	req(2, "GET", paths[2], "", 404)
}
