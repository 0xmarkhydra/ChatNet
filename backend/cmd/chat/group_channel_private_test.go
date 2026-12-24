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
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("pc_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign(secret, ids[i], name, name)
		if e != nil {
			t.Fatal(e)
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
		mux.Handle(pattern, authx.Middleware(secret, h))
	}
	mux.Handle("POST /api/conversations/{id}/typing", authx.Middleware(secret, http.HandlerFunc(s.sendTyping)))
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
}
