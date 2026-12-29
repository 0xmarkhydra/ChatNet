package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type standardChatScenario struct {
	Version                              int
	Actors, GroupMembers, PrivateMembers []string
	Blocks                               [][2]string
	Messages                             []struct {
		Key, Room, Channel, Sender, Text, ReplyTo, Media string
		Silent                                           bool
		VisibleTo                                        []string
	}
}

// Stable scenario keys map to fresh database-generated identities, so the
// Redis recipient channels never collide with another test's synthetic users.
func TestStandardChatScenarioIntegration(t *testing.T) {
	raw, err := os.ReadFile("testdata/standard-chat-v1/scenario.json")
	if err != nil {
		t.Fatal(err)
	}
	var data standardChatScenario
	if err = json.Unmarshal(raw, &data); err != nil {
		t.Fatal(err)
	}
	if data.Version != 1 || len(data.Actors) != 6 || len(data.Messages) != 12 {
		t.Fatal("incomplete chat scenario")
	}
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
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
	actors := map[string]int64{}
	names, tokens := map[string]string{}, map[string]string{}
	rooms := map[string]int64{}
	const secret = "standard-chat-fixture"
	marker := fmt.Sprintf("qa_chat_%d", time.Now().UnixNano())
	// Delete only identities and conversations created by this test. No Redis
	// flush; the unique user and room IDs leave other test keys untouched.
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		for _, room := range rooms {
			if _, e := db.Exec(cleanup, "DELETE FROM conversations WHERE id=$1", room); e != nil {
				t.Errorf("cleanup conversation: %v", e)
			}
		}
		for _, uid := range actors {
			if _, e := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", uid); e != nil {
				t.Errorf("cleanup actor: %v", e)
			}
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for _, a := range data.Actors {
		name := marker + "_" + a
		var uid int64
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", name+"@example.invalid", name, a).Scan(&uid); err != nil {
			t.Fatal(err)
		}
		actors[a] = uid
		names[a] = name
		tokens[a], err = authx.Sign(secret, uid, name, a)
		if err != nil {
			t.Fatal(err)
		}
	}
	firstBucket := time.Now().Unix() / 3600
	keys := func(end int64) []string {
		var owned []string
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:community:create:%d:%d", bucket, actors["owner"]))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("standard chat fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("standard chat fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("standard chat fixture keys remain", err)
		}
	}()
	for _, a := range data.GroupMembers {
		if a != "owner" {
			exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", actors["owner"], actors[a])
		}
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'pending')", actors["owner"], actors["stranger"])
	// Reuse the original, small PNG/MP4 pattern assets from the feed fixture.
	type asset struct {
		name, mime, kind string
		body             []byte
	}
	assets := map[string]asset{}
	for _, a := range []asset{{name: "travel-test-pattern.png", mime: "image/png", kind: "image"}, {name: "travel-test-pattern.mp4", mime: "video/mp4", kind: "video"}} {
		b, e := os.ReadFile("../feed/testdata/standard-scenario-v1/" + a.name)
		if e != nil {
			t.Fatal(e)
		}
		a.body = b
		assets[a.kind] = a
	}
	objects := map[string]asset{}
	media := map[string]mediax.AttachmentInput{}
	for _, m := range data.Messages {
		if m.Media != "" {
			a, ok := assets[m.Media]
			if !ok {
				t.Fatal("unknown media", m.Media)
			}
			key := fmt.Sprintf("chatnet/chat/%d/%s-%s", actors[m.Sender], m.Key, a.name)
			objects["/fixture/"+key] = a
			media[m.Key] = mediax.AttachmentInput{StorageRef: "s3://fixture/" + key, Name: a.name, ContentType: a.mime, Kind: a.kind, SizeBytes: int64(len(a.body))}
		}
	}
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		a, ok := objects[r.URL.Path]
		if !ok {
			http.NotFound(w, r)
			return
		}
		if r.Method != "GET" && r.Method != "HEAD" {
			t.Error("unexpected storage call")
			w.WriteHeader(405)
			return
		}
		w.Header().Set("Content-Type", a.mime)
		http.ServeContent(w, r, a.name, time.Time{}, bytes.NewReader(a.body))
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "MEDIA_PUBLIC_ORIGIN": "https://media.example.invalid"} {
		t.Setenv(k, v)
	}
	store := objectstore.NewFromEnv()
	makeMux := func(s *server) *http.ServeMux {
		mux := http.NewServeMux()
		for route, h := range map[string]http.HandlerFunc{
			"POST /api/conversations/direct": s.createDirect, "POST /api/conversations/groups": s.createGroup,
			"GET /api/conversations": s.listConversations, "GET /api/conversations/{id}/messages": s.listMessages, "POST /api/conversations/{id}/messages": s.createMessage,
			"PATCH /api/messages/{id}": s.editMessage, "DELETE /api/messages/{id}": s.deleteMessage,
			"DELETE /api/conversations/{id}/history": s.clearConversationHistory, "POST /api/conversations/{id}/read": s.markRead,
			"PUT /api/conversations/{id}/read-state": s.setConversationReadState,
			"GET /api/conversations/{id}/channels":   s.listGroupChannels, "POST /api/conversations/{id}/channels": s.createGroupChannel,
			"POST /api/conversations/{id}/channel-read": s.markGroupChannelRead, "GET /api/conversations/{id}/shared": s.listSharedContent,
			"GET /api/search/quick": s.quickChatSearch,
		} {
			mux.Handle(route, authx.Middleware(secret, h))
		}
		mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
		mux.Handle("DELETE /api/conversations/{id}/channels/{channelId}/members/{userId}", authx.Middleware(secret, http.HandlerFunc(s.changePrivateChannelMember)))
		return mux
	}
	mux := makeMux(&server{db: db, redis: rdb, jwtSecret: secret, storage: store})
	call := func(t *testing.T, actor, method, path string, body any, want int) []byte {
		t.Helper()
		b, e := json.Marshal(body)
		if e != nil {
			t.Fatal(e)
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(b)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s %s got %d want %d: %s", actor, method, path, w.Code, want, w.Body.String())
		}
		return w.Body.Bytes()
	}
	decode := func(t *testing.T, b []byte, out any) {
		t.Helper()
		if e := json.Unmarshal(b, out); e != nil {
			t.Fatal(e)
		}
	}
	var direct, group conversation
	decode(t, call(t, "owner", "POST", "/api/conversations/direct", map[string]string{"username": names["friend"]}, 201), &direct)
	rooms["direct"] = direct.ID
	var members []string
	for _, a := range data.GroupMembers {
		if a != "owner" {
			members = append(members, names[a])
		}
	}
	decode(t, call(t, "owner", "POST", "/api/conversations/groups", map[string]any{"name": "QA · Hành trình Đà Lạt", "usernames": members}, 201), &group)
	rooms["group"] = group.ID
	if direct.ID <= 0 || group.ID <= 0 || direct.MemberCount != 2 || group.MemberCount != len(data.GroupMembers) {
		t.Fatalf("unexpected rooms: %+v %+v", direct, group)
	}
	path := func(room string) string { return fmt.Sprintf("/api/conversations/%d", rooms[room]) }
	channels := map[string]int64{"general": 0}
	var public, private groupChannel
	decode(t, call(t, "owner", "POST", path("group")+"/channels", map[string]any{"name": "QA destinations"}, 201), &public)
	var allowed []int64
	for _, a := range data.PrivateMembers {
		if a != "owner" {
			allowed = append(allowed, actors[a])
		}
	}
	decode(t, call(t, "owner", "POST", path("group")+"/channels", map[string]any{"name": "QA private itinerary", "private": true, "memberIds": allowed, "notifyGroup": false}, 201), &private)
	if public.ID <= 0 || private.ID <= 0 || public.Private || !private.Private {
		t.Fatal("invalid channels")
	}
	channels["public"], channels["private"] = public.ID, private.ID
	// Arrange both directions of the block after the legitimate group exists.
	for _, p := range data.Blocks {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", actors[p[0]], actors[p[1]])
	}
	for _, a := range []string{"blocked", "reverse"} {
		call(t, "owner", "POST", "/api/conversations/direct", map[string]string{"username": names[a]}, 403)
	}
	subs := map[string]*redis.PubSub{}
	for _, a := range data.Actors {
		sub := rdb.Subscribe(ctx, userChannel(actors[a]))
		defer sub.Close()
		deadline, stop := context.WithTimeout(ctx, 3*time.Second)
		_, e := sub.Receive(deadline)
		stop()
		if e != nil {
			t.Fatal(e)
		}
		subs[a] = sub
	}
	// A marker sent after the synchronous handler bounds the actual Redis
	// observation, including absence of unauthorized or duplicate fanout.
	verifyFanout := func(t *testing.T, m message, want []string) {
		t.Helper()
		barrier := fmt.Sprintf("%s-%d-%d", marker, m.ID, time.Now().UnixNano())
		for _, a := range data.Actors {
			deadline, stop := context.WithTimeout(ctx, 3*time.Second)
			if e := rdb.Publish(deadline, userChannel(actors[a]), barrier).Err(); e != nil {
				stop()
				t.Fatal(e)
			}
			seen := 0
			for {
				evt, e := subs[a].ReceiveMessage(deadline)
				if e != nil {
					stop()
					t.Fatal(e)
				}
				if evt.Payload == barrier {
					break
				}
				var update realtimeEvent
				if json.Unmarshal([]byte(evt.Payload), &update) == nil && update.Type == "message" && update.Message != nil && update.Message.ID == m.ID {
					if update.Message.Text != m.Text || update.ConversationID != m.ConversationID {
						stop()
						t.Fatal("wrong message event", a)
					}
					seen++
				}
			}
			stop()
			n := 0
			if slices.Contains(want, a) {
				n = 1
			}
			if seen != n {
				t.Fatalf("fanout %s id=%d got %d want %d", a, m.ID, seen, n)
			}
		}
	}
	saved := map[string]message{}
	bodies := map[string]map[string]any{}
	// Reuse existing ACK, replay and history reads to check durable data,
	// not viewer-specific read state or per-session media download URLs.
	checkMessageData := func(got, want message) {
		t.Helper()
		// The create ACK omits the default text kind; persisted reads
		// include it. Both represent the same ordinary message.
		if got.Kind == "" {
			got.Kind = "text"
		}
		if want.Kind == "" {
			want.Kind = "text"
		}
		if got.ID != want.ID || got.ConversationID != want.ConversationID || got.ChannelID != want.ChannelID ||
			got.SenderID != want.SenderID || got.Sender != want.Sender || got.SenderDisplayName != want.SenderDisplayName ||
			got.Text != want.Text || got.ClientID != want.ClientID || got.Kind != want.Kind || got.Silent != want.Silent ||
			!got.CreatedAt.Equal(want.CreatedAt) || got.Deleted != want.Deleted ||
			!reflect.DeepEqual(got.ReplyToMessageID, want.ReplyToMessageID) || got.ReplyToSender != want.ReplyToSender ||
			got.ReplyToDisplayName != want.ReplyToDisplayName || got.ReplyToText != want.ReplyToText ||
			len(got.Attachments) != len(want.Attachments) {
			t.Fatalf("message %d durable data changed", want.ID)
		}
		for i, a := range got.Attachments {
			expected := want.Attachments[i]
			a.URL, expected.URL = "", ""
			if a != expected {
				t.Fatalf("message %d attachment %d metadata changed", want.ID, i)
			}
		}
	}
	for _, m := range data.Messages {
		body := map[string]any{"text": m.Text, "clientId": "fixture-" + strings.ReplaceAll(m.Key, "_", "-"), "channelId": channels[m.Channel], "silent": m.Silent}
		if m.Media != "" {
			body["attachments"] = []mediax.AttachmentInput{media[m.Key]}
		}
		if m.ReplyTo != "" {
			body["replyToMessageId"] = saved[m.ReplyTo].ID
		}
		var got message
		decode(t, call(t, m.Sender, "POST", path(m.Room)+"/messages", body, 201), &got)
		if got.ID <= 0 || got.Text != m.Text || got.SenderID != actors[m.Sender] || got.ChannelID != channels[m.Channel] ||
			got.ClientID != body["clientId"] || got.Silent != m.Silent || got.ConversationID != rooms[m.Room] ||
			got.Sender != names[m.Sender] || got.CreatedAt.IsZero() {
			t.Fatalf("wrong created message %+v", got)
		}
		if m.ReplyTo != "" && (got.ReplyToMessageID == nil || *got.ReplyToMessageID != saved[m.ReplyTo].ID) {
			t.Fatal("wrong reply reference", m.Key)
		}
		if m.Media != "" {
			a := assets[m.Media]
			if len(got.Attachments) != 1 || got.Attachments[0].Kind != a.kind || got.Attachments[0].ContentType != a.mime ||
				got.Attachments[0].SizeBytes != int64(len(a.body)) || got.Attachments[0].Name != media[m.Key].Name ||
				got.Attachments[0].StorageRef != media[m.Key].StorageRef || got.Attachments[0].ID <= 0 {
				t.Fatal("media metadata mismatch", m.Key)
			}
		} else if len(got.Attachments) != 0 {
			t.Fatal("unexpected attachment", m.Key)
		}
		saved[m.Key], bodies[m.Key] = got, body
		verifyFanout(t, got, m.VisibleTo)
	}
	// A fresh pool and server simulate reconnect after the ACK is lost.
	reopened, e := pgxpool.NewWithConfig(ctx, cfg.Copy())
	if e != nil {
		t.Fatal(e)
	}
	defer reopened.Close()
	if e = database.Migrate(ctx, reopened); e != nil {
		t.Fatal(e)
	}
	mux = makeMux(&server{db: reopened, redis: rdb, jwtSecret: secret, storage: store})
	for _, m := range data.Messages {
		var replay message
		decode(t, call(t, m.Sender, "POST", path(m.Room)+"/messages", bodies[m.Key], 200), &replay)
		if replay.ID != saved[m.Key].ID || replay.Text != m.Text {
			t.Fatal("replay mismatch", m.Key)
		}
		checkMessageData(replay, saved[m.Key])
		verifyFanout(t, replay, nil)
	}
	changed := map[string]any{"clientId": "fixture-direct1", "text": "changed"}
	call(t, "owner", "POST", path("direct")+"/messages", changed, 409)
	var count int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=ANY($1::bigint[])", []int64{direct.ID, group.ID}).Scan(&count); e != nil || count != len(data.Messages) {
		t.Fatalf("message count %d err=%v", count, e)
	}
	// Compare complete history against the manifest, with a small cursor page
	// and exact IDs; outsiders get 403 and excluded private members get 404.
	for _, a := range data.Actors {
		for _, rc := range [][2]string{{"direct", "general"}, {"group", "general"}, {"group", "public"}, {"group", "private"}} {
			r, ch := rc[0], rc[1]
			base := fmt.Sprintf("%s/messages?channelId=%d&limit=2", path(r), channels[ch])
			if (r == "direct" && a != "owner" && a != "friend") || (r == "group" && !slices.Contains(data.GroupMembers, a)) {
				call(t, a, "GET", base, nil, 403)
				continue
			}
			if ch == "private" && !slices.Contains(data.PrivateMembers, a) {
				call(t, a, "GET", base, nil, 404)
				continue
			}
			want := map[int64]message{}
			for _, m := range data.Messages {
				if m.Room == r && m.Channel == ch && slices.Contains(m.VisibleTo, a) {
					want[saved[m.Key].ID] = saved[m.Key]
				}
			}
			before := int64(0)
			for i := 0; i <= len(data.Messages); i++ {
				page := base
				if before > 0 {
					page += fmt.Sprintf("&before=%d", before)
				}
				var rows []message
				decode(t, call(t, a, "GET", page, nil, 200), &rows)
				if len(rows) == 0 {
					break
				}
				for _, m := range rows {
					v, ok := want[m.ID]
					if !ok || v.Text != m.Text {
						t.Fatalf("history mismatch %s %s id=%d", a, ch, m.ID)
					}
					checkMessageData(m, v)
					delete(want, m.ID)
				}
				before = rows[0].ID
			}
			if len(want) != 0 {
				t.Fatal("missing history", a, ch, want)
			}
		}
	}
	// A visible media capability must return the actual bytes, including a
	// range request. After revoking a private member, that old link stops working.
	var privateRows []message
	decode(t, call(t, "friend", "GET", fmt.Sprintf("%s/messages?channelId=%d", path("group"), private.ID), nil, 200), &privateRows)
	var capability string
	for _, m := range privateRows {
		if m.ID == saved["private1"].ID && len(m.Attachments) == 1 {
			u, e := url.Parse(m.Attachments[0].URL)
			if e != nil || u.Host != "media.example.invalid" || u.Path != fmt.Sprintf("/api/media/chat/%d", m.Attachments[0].ID) {
				t.Fatal("unscoped private media")
			}
			capability = u.RequestURI()
		}
	}
	if capability == "" {
		t.Fatal("missing private media capability")
	}
	fetch := func(path, byteRange string, status int) []byte {
		r := httptest.NewRequest("GET", path, nil).WithContext(ctx)
		if byteRange != "" {
			r.Header.Set("Range", byteRange)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("media got %d want %d", w.Code, status)
		}
		return w.Body.Bytes()
	}
	if !bytes.Equal(fetch(capability, "", 200), assets["video"].body) || !bytes.Equal(fetch(capability, "bytes=0-15", 206), assets["video"].body[:16]) {
		t.Fatal("media bytes changed")
	}
	call(t, "member", "POST", path("group")+"/messages", map[string]any{"text": "denied", "channelId": private.ID}, 404)
	call(t, "member", "POST", path("group")+"/channel-read", map[string]any{"channelId": private.ID}, 404)
	for _, a := range []string{"member", "blocked", "reverse"} {
		for _, q := range []string{fmt.Sprintf("%s/shared?kind=links&channelId=%d", path("group"), private.ID), fmt.Sprintf("%s/messages?channelId=%d", path("group"), private.ID)} {
			call(t, a, "GET", q, nil, 404)
		}
		if b := call(t, a, "GET", "/api/search/quick?q=privateitineraryfixture", nil, 200); bytes.Contains(b, []byte("privateitineraryfixture")) {
			t.Fatal("private search leak", a)
		}
	}
	// Per-channel unread counts and cursor remain isolated from one another.
	badges := func() map[int64]int64 {
		var rows []groupChannel
		decode(t, call(t, "friend", "GET", path("group")+"/channels", nil, 200), &rows)
		out := map[int64]int64{}
		for _, ch := range rows {
			out[ch.ID] = ch.UnreadCount
		}
		return out
	}
	initial := badges()
	if initial[0] != 4 || initial[public.ID] != 2 || initial[private.ID] != 1 {
		t.Fatal("unexpected initial badges", initial)
	}
	var receipt struct{ LastReadMessageID int64 }
	for i := 0; i < 2; i++ {
		decode(t, call(t, "friend", "POST", path("group")+"/channel-read", map[string]any{"channelId": private.ID}, 200), &receipt)
		if receipt.LastReadMessageID != saved["private2"].ID {
			t.Fatal("private receipt mismatch", receipt)
		}
	}
	after := badges()
	if after[private.ID] != 0 || after[0] != initial[0] || after[public.ID] != initial[public.ID] {
		t.Fatal("cross-channel receipt", after)
	}
	decode(t, call(t, "friend", "POST", path("direct")+"/read", nil, 200), &receipt)
	if receipt.LastReadMessageID != saved["direct3"].ID {
		t.Fatal("direct receipt mismatch", receipt)
	}
	if !t.Run("explicit read state commit recovery", func(t *testing.T) {
		// Reuse the established direct/group/private histories; keep this
		// lifecycle independent of the original per-channel receipt checks.
		verifyFanout(t, saved["direct1"], nil)
		for _, tc := range []struct {
			room, actor string
			wantRead    int64
		}{{"direct", "owner", saved["direct3"].ID}, {"group", "member", 0}} {
			id, actorID := rooms[tc.room], actors[tc.actor]
			exec("UPDATE conversation_members SET manual_unread=FALSE,last_read_message_id=0 WHERE conversation_id=$1 AND user_id=$2", id, actorID)
			exec("DELETE FROM group_channel_reads WHERE conversation_id=$1 AND user_id=$2", id, actorID)
			primary, secondary := tc.actor+"-read-primary", tc.actor+"-read-secondary"
			for _, device := range []string{primary, secondary} {
				tokens[device], err = authx.Sign(secret, actorID, names[tc.actor], tc.actor, device)
				if err != nil {
					t.Fatal(err)
				}
			}
			endpoint := path(tc.room) + "/read-state"
			body := func(unread bool) map[string]bool { return map[string]bool{"unread": unread} }
			snapshot := func(otherOnly bool) string {
				t.Helper()
				var rows string
				if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'members',(SELECT jsonb_agg(to_jsonb(cm) ORDER BY cm.user_id) FROM conversation_members cm WHERE cm.conversation_id=$1 AND (NOT $3 OR cm.user_id<>$2)),
 'channels',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.user_id,r.channel_id) FROM group_channel_reads r WHERE r.conversation_id=$1 AND (NOT $3 OR r.user_id<>$2)),
 'messages',(SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id) FROM messages m WHERE m.conversation_id=$1))::text`, id, actorID, otherOnly).Scan(&rows); e != nil {
					t.Fatal(e)
				}
				return rows
			}
			type readView struct {
				Manual bool
				Unread int
			}
			view := func() [2]readView {
				t.Helper()
				var result [2]readView
				for i, device := range []string{primary, secondary} {
					var list []conversation
					decode(t, call(t, device, "GET", fmt.Sprintf("/api/conversations?id=%d", id), nil, 200), &list)
					if len(list) != 1 || list[0].ID != id {
						t.Fatal("conversation missing from device view", device)
					}
					result[i] = readView{list[0].ManualUnread, list[0].UnreadCount}
				}
				if result[0] != result[1] {
					t.Fatal("device views differ")
				}
				return result
			}
			checkEvents := func(markRead, success bool) {
				t.Helper()
				for _, a := range data.Actors {
					barrier := fmt.Sprintf("%s-read-%d-%s", marker, time.Now().UnixNano(), a)
					deadline, stop := context.WithTimeout(ctx, 3*time.Second)
					if e := rdb.Publish(deadline, userChannel(actors[a]), barrier).Err(); e != nil {
						stop()
						t.Fatal(e)
					}
					var seen []string
					for {
						msg, e := subs[a].ReceiveMessage(deadline)
						if e != nil {
							stop()
							t.Fatal(e)
						}
						if msg.Payload == barrier {
							break
						}
						var evt realtimeEvent
						if json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.ConversationID != id || evt.Message != nil {
							stop()
							t.Fatal("unexpected read state event", a)
						}
						if evt.Type == "conversation.read" && (evt.ReaderID != actorID || evt.LastReadMessageID != tc.wantRead) {
							stop()
							t.Fatal("incorrect read receipt", a)
						}
						seen = append(seen, evt.Type)
					}
					stop()
					var want []string
					if success && markRead && tc.room == "direct" && (a == "owner" || a == "friend") {
						want = append(want, "conversation.read")
					}
					if success && a == tc.actor {
						want = append(want, "conversation.updated")
					}
					if !slices.Equal(seen, want) {
						t.Fatalf("read event recipient %s got %v want %v", a, seen, want)
					}
				}
			}
			state := func(manual bool, cursor int64, channelCount int) {
				t.Helper()
				var flag bool
				var readID int64
				var n int
				if e := db.QueryRow(ctx, `SELECT cm.manual_unread,cm.last_read_message_id,(SELECT count(*) FROM group_channel_reads r WHERE r.conversation_id=$1 AND r.user_id=$2) FROM conversation_members cm WHERE cm.conversation_id=$1 AND cm.user_id=$2`, id, actorID).Scan(&flag, &readID, &n); e != nil || flag != manual || readID != cursor || n != channelCount {
					t.Fatalf("read state %v/%d/%d want %v/%d/%d: %v", flag, readID, n, manual, cursor, channelCount, e)
				}
				if v := view()[0]; v.Manual != manual {
					t.Fatal("manual unread does not match device view")
				}
			}
			fault := func(device string, unread bool) {
				t.Helper()
				before, projections := snapshot(false), view()
				ident := fmt.Sprintf("read_fixture_%d_%d", id, actorID)
				exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture read state commit fault'; END $$")
				defer func() {
					if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
						t.Error(e)
					}
				}()
				exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON conversation_members DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d AND NEW.manual_unread IS DISTINCT FROM OLD.manual_unread) EXECUTE FUNCTION %s()", ident, id, actorID, ident))
				defer func() {
					if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON conversation_members"); e != nil {
						t.Error(e)
					}
				}()
				call(t, device, "PUT", endpoint, body(unread), 500)
				if snapshot(false) != before || view() != projections {
					t.Fatal("commit failure changed state or device view", tc.room)
				}
				checkEvents(!unread, false)
			}
			otherState := snapshot(true)
			state(false, 0, 0)
			call(t, "stranger", "PUT", endpoint, body(false), 403)
			checkEvents(true, false)
			fault(primary, true)
			call(t, secondary, "PUT", endpoint, body(true), 200)
			state(true, 0, 0)
			checkEvents(false, true)
			fault(secondary, false)
			call(t, primary, "PUT", endpoint, body(false), 200)
			if tc.room == "direct" {
				state(false, tc.wantRead, 0)
			} else {
				state(false, 0, 2)
				for channel, want := range map[int64]int64{0: saved["group_member"].ID, public.ID: saved["public2"].ID} {
					var got int64
					if e := db.QueryRow(ctx, "SELECT last_read_message_id FROM group_channel_reads WHERE conversation_id=$1 AND user_id=$2 AND channel_id=$3", id, actorID, channel).Scan(&got); e != nil || got != want {
						t.Fatalf("visible channel cursor %d got %d want %d: %v", channel, got, want, e)
					}
				}
				call(t, secondary, "GET", fmt.Sprintf("%s/messages?channelId=%d", path(tc.room), private.ID), nil, 404)
			}
			if view()[0].Unread != 0 || snapshot(true) != otherState {
				t.Fatal("read retry affected another actor or did not clear unread", tc.room)
			}
			checkEvents(true, true)
		}
	}) {
		t.FailNow()
	}
	call(t, "friend", "POST", path("group")+"/messages", map[string]any{"forwarded": true, "forwardSourceMessageId": saved["private1"].ID}, 404)
	call(t, "owner", "DELETE", fmt.Sprintf("%s/channels/%d/members/%d", path("group"), private.ID, actors["friend"]), nil, 204)
	fetch(capability, "", 404)
	call(t, "friend", "GET", fmt.Sprintf("%s/messages?channelId=%d", path("group"), private.ID), nil, 404)
	if e = db.QueryRow(ctx, "SELECT count(*) FROM message_attachments a JOIN messages m ON m.id=a.message_id WHERE m.conversation_id=ANY($1::bigint[])", []int64{direct.ID, group.ID}).Scan(&count); e != nil || count != 2 {
		t.Fatalf("attachment replay count %d err=%v", count, e)
	}
	if !t.Run("message mutation commit recovery", func(t *testing.T) {
		target, reply, other := saved["direct1"], saved["direct2"], saved["direct3"]
		targetPath := fmt.Sprintf("/api/messages/%d", target.ID)
		exec("INSERT INTO message_pins(message_id,pinned_by) VALUES($1,$2)", target.ID, actors["owner"])
		exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','fixture original translation','fixture','fixture')", target.ID)
		// No other pending publications should be attributed to this mutation.
		verifyFanout(t, target, nil)
		checkEvents := func(text string, deleted bool, want ...string) {
			t.Helper()
			for _, a := range data.Actors {
				barrier := fmt.Sprintf("%s-mutation-%d-%s", marker, time.Now().UnixNano(), a)
				deadline, stop := context.WithTimeout(ctx, 3*time.Second)
				if e := rdb.Publish(deadline, userChannel(actors[a]), barrier).Err(); e != nil {
					stop()
					t.Fatal(e)
				}
				var seen []string
				for {
					msg, e := subs[a].ReceiveMessage(deadline)
					if e != nil {
						stop()
						t.Fatal(e)
					}
					if msg.Payload == barrier {
						break
					}
					var evt realtimeEvent
					if json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.ConversationID != direct.ID {
						stop()
						t.Fatal("unexpected mutation event", a)
					}
					switch evt.Type {
					case "message.updated":
						if evt.Message == nil || evt.Message.ID != target.ID || evt.Message.Text != text || evt.Message.Deleted != deleted {
							stop()
							t.Fatal("incorrect mutation event", a)
						}
					case "pins.updated":
						if evt.MessageID != target.ID {
							stop()
							t.Fatal("incorrect pin event", a)
						}
					default:
						stop()
						t.Fatal("unexpected mutation event type", evt.Type)
					}
					seen = append(seen, evt.Type)
				}
				stop()
				var expected []string
				if a == "owner" || a == "friend" {
					expected = want
				}
				if !slices.Equal(seen, expected) {
					t.Fatalf("mutation recipient %s got %v want %v", a, seen, expected)
				}
			}
		}
		readDirect := func(actor string) []message {
			t.Helper()
			var list []message
			decode(t, call(t, actor, "GET", path("direct")+"/messages?target=en", nil, 200), &list)
			return list
		}
		imageCap := ""
		for _, m := range readDirect("friend") {
			if m.ID == target.ID && len(m.Attachments) == 1 {
				u, e := url.Parse(m.Attachments[0].URL)
				if e != nil || u.Host != "media.example.invalid" || u.Path != fmt.Sprintf("/api/media/chat/%d", m.Attachments[0].ID) {
					t.Fatal("invalid direct image capability")
				}
				imageCap = u.RequestURI()
			}
		}
		if imageCap == "" || !bytes.Equal(fetch(imageCap, "", 200), assets["image"].body) {
			t.Fatal("direct image missing")
		}
		view := func() [2]string {
			t.Helper()
			var result [2]string
			for i, a := range []string{"owner", "friend"} {
				list := readDirect(a)
				for j := range list {
					for k := range list[j].Attachments {
						list[j].Attachments[k].URL = "" // Signed capabilities may rotate.
					}
				}
				raw, e := json.Marshal(list)
				if e != nil {
					t.Fatal(e)
				}
				result[i] = string(raw)
			}
			return result
		}
		snapshot := func() []string {
			t.Helper()
			var result []string
			read := func(table, predicate string, arg any) {
				t.Helper()
				var rows string
				if e := db.QueryRow(ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY to_jsonb(x)::text),'[]'::jsonb)::text FROM "+table+" x WHERE "+predicate, arg).Scan(&rows); e != nil {
					t.Fatal(e)
				}
				result = append(result, rows)
			}
			read("conversations", "id=$1", direct.ID)
			read("conversation_members", "conversation_id=$1", direct.ID)
			read("messages", "id=$1", target.ID)
			read("messages", "id=ANY($1::bigint[])", []int64{reply.ID, other.ID})
			read("message_attachments", "message_id=$1", target.ID)
			read("message_pins", "message_id=$1", target.ID)
			read("message_translations", "message_id=$1", target.ID)
			return result
		}
		checkView := func(text, translation string, deleted bool) {
			t.Helper()
			for _, a := range []string{"owner", "friend"} {
				list := readDirect(a)
				if len(list) != 3 {
					t.Fatalf("unexpected direct history length %d", len(list))
				}
				byID := map[int64]message{}
				for _, m := range list {
					byID[m.ID] = m
				}
				m, ok := byID[target.ID]
				wantMedia := 1
				if deleted {
					wantMedia = 0
				}
				if !ok || m.Text != text || m.Deleted != deleted || m.TranslatedText != translation || len(m.Attachments) != wantMedia || (deleted && m.EditedAt != nil) {
					t.Fatal("unexpected message state", a)
				}
				if byID[reply.ID].Text != reply.Text || byID[reply.ID].ReplyToText != text || byID[other.ID].Text != other.Text {
					t.Fatal("reply preview or unrelated message changed", a)
				}
			}
			call(t, "stranger", "GET", path("direct")+"/messages", nil, 403)
		}
		fault := func(method string, body any) {
			t.Helper()
			before, api := snapshot(), view()
			ident := fmt.Sprintf("mutation_fixture_%d", target.ID)
			exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture mutation commit fault'; END $$")
			defer func() {
				if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
					t.Error(e)
				}
			}()
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON messages DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.user_id=%d) EXECUTE FUNCTION %s()", ident, target.ID, actors["owner"], ident))
			defer func() {
				if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON messages"); e != nil {
					t.Error(e)
				}
			}()
			call(t, "owner", method, targetPath, body, 503)
			if !slices.Equal(snapshot(), before) || view() != api || !bytes.Equal(fetch(imageCap, "", 200), assets["image"].body) {
				t.Fatal("commit failure changed message, view, or image data")
			}
			checkEvents("", false)
		}
		// The existing editor measures the trimmed text in UTF-8 bytes.
		// Exercise the actual boundary using multibyte content and ASCII.
		edited := strings.Repeat("🌍", 999) + "旅!"
		editBody := map[string]string{"text": "  " + edited + "  "}
		checkView(target.Text, "fixture original translation", false)
		for _, a := range []string{"friend", "stranger"} {
			call(t, a, "PATCH", targetPath, editBody, 404)
			call(t, a, "DELETE", targetPath, nil, 404)
		}
		checkEvents("", false)
		original := snapshot()
		originalView := view()
		for _, invalid := range []string{edited + "a", strings.Repeat("🌍", 1001), " \t\n "} {
			call(t, "owner", "PATCH", targetPath, map[string]string{"text": invalid}, 400)
			if !slices.Equal(snapshot(), original) || view() != originalView {
				t.Fatal("invalid edit changed existing message, translation, attachment or reply")
			}
			checkEvents("", false)
		}
		fault("PATCH", editBody)
		var updated message
		decode(t, call(t, "owner", "PATCH", targetPath, editBody, 200), &updated)
		if updated.ID != target.ID || updated.Text != edited || updated.EditedAt == nil {
			t.Fatal("edit did not preserve message identity")
		}
		afterEdit := snapshot()
		if !slices.Equal(afterEdit[:2], original[:2]) || !slices.Equal(afterEdit[3:6], original[3:6]) || afterEdit[6] != "[]" {
			t.Fatal("edit changed unrelated metadata, or did not invalidate translation")
		}
		checkView(edited, "", false)
		checkEvents(edited, false, "message.updated")
		exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','fixture edited translation','fixture','fixture')", target.ID)
		checkView(edited, "fixture edited translation", false)
		fault("DELETE", nil)
		var recalled message
		decode(t, call(t, "owner", "DELETE", targetPath, nil, 200), &recalled)
		if recalled.ID != target.ID || !recalled.Deleted || recalled.Text != "" || recalled.EditedAt != nil || len(recalled.Attachments) != 0 {
			t.Fatal("recall did not preserve the tombstone")
		}
		afterRecall := snapshot()
		if !slices.Equal(afterRecall[:2], original[:2]) || afterRecall[3] != original[3] || !slices.Equal(afterRecall[4:], []string{"[]", "[]", "[]"}) {
			t.Fatal("recall changed unrelated records or retained target children")
		}
		checkView("", "", true)
		fetch(imageCap, "", 403) // Direct attachment is no longer available.
		checkEvents("", true, "message.updated", "pins.updated")
		call(t, "owner", "DELETE", targetPath, nil, 404)
		call(t, "owner", "PATCH", targetPath, editBody, 404)
		checkEvents("", false)
		if !slices.Equal(snapshot(), afterRecall) {
			t.Fatal("replayed recall or edit changed the tombstone")
		}
	}) {
		t.FailNow()
	}
	call(t, "stranger", "DELETE", path("direct")+"/history", nil, 403)
	call(t, "owner", "DELETE", path("direct")+"/history", nil, 200)
	var rows []message
	decode(t, call(t, "owner", "GET", path("direct")+"/messages", nil, 200), &rows)
	if len(rows) != 0 {
		t.Fatal("clear not local", rows)
	}
	decode(t, call(t, "friend", "GET", path("direct")+"/messages", nil, 200), &rows)
	if len(rows) != 3 {
		t.Fatal("peer history lost", rows)
	}
	var later message
	decode(t, call(t, "friend", "POST", path("direct")+"/messages", map[string]string{"text": "QA · Sau khi xóa lịch sử", "clientId": "fixture-after-clear"}, 201), &later)
	verifyFanout(t, later, []string{"owner", "friend"})
	decode(t, call(t, "owner", "GET", fmt.Sprintf("%s/messages?after=%d", path("direct"), saved["direct3"].ID), nil, 200), &rows)
	if len(rows) != 1 || rows[0].ID != later.ID {
		t.Fatal("reconnect missed new message", rows)
	}
	if e = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=ANY($1::bigint[])", []int64{direct.ID, group.ID}).Scan(&count); e != nil || count != len(data.Messages)+1 {
		t.Fatalf("durable rows %d err=%v", count, e)
	}
	// Forward an ordinary public-channel message after the local history clear.
	// The destination keeps its own snapshot when the source is edited later.
	source := saved["public1"]
	body := map[string]any{"forwarded": true, "forwardSourceMessageId": source.ID, "clientId": "fixture-forward-after-clear"}
	var forwarded message
	decode(t, call(t, "owner", "POST", path("direct")+"/messages", body, 201), &forwarded)
	if forwarded.ID == source.ID || forwarded.ID <= later.ID || forwarded.ConversationID != direct.ID || forwarded.SenderID != actors["owner"] || !forwarded.Forwarded || forwarded.Text != source.Text || forwarded.ReplyToMessageID != nil || len(forwarded.Attachments) != 0 {
		t.Fatalf("wrong forward snapshot: %+v", forwarded)
	}
	verifyFanout(t, forwarded, []string{"owner", "friend"})
	var sourceText string
	if e = db.QueryRow(ctx, "SELECT text FROM messages WHERE id=$1", source.ID).Scan(&sourceText); e != nil || sourceText != source.Text {
		t.Fatalf("forward changed source: %q %v", sourceText, e)
	}
	updatedText := "QA · Điểm đến mới 日本"
	var editedSource message
	decode(t, call(t, "owner", "PATCH", fmt.Sprintf("/api/messages/%d", source.ID), map[string]string{"text": updatedText}, 200), &editedSource)
	if editedSource.ID != source.ID || editedSource.Text != updatedText || editedSource.EditedAt == nil {
		t.Fatal("source edit did not persist")
	}
	for _, actor := range []string{"owner", "friend"} {
		var history []message
		decode(t, call(t, actor, "GET", fmt.Sprintf("%s/messages?after=%d", path("direct"), saved["direct3"].ID), nil, 200), &history)
		if len(history) != 2 || history[0].ID != later.ID || history[1].ID != forwarded.ID || history[1].Text != source.Text || !history[1].Forwarded || history[1].ClientID != forwarded.ClientID || !history[1].CreatedAt.Equal(forwarded.CreatedAt) {
			t.Fatalf("forward snapshot changed for %s: %+v", actor, history)
		}
	}
	for range 2 {
		var replay message
		decode(t, call(t, "owner", "POST", path("direct")+"/messages", body, 200), &replay)
		if replay.ID != forwarded.ID || replay.Text != source.Text || !replay.Forwarded || !replay.CreatedAt.Equal(forwarded.CreatedAt) {
			t.Fatalf("forward replay changed snapshot: %+v", replay)
		}
		verifyFanout(t, replay, nil)
	}
	var durableText string
	var durableForwarded bool
	if e = db.QueryRow(ctx, "SELECT text,forwarded FROM messages WHERE id=$1 AND conversation_id=$2", forwarded.ID, direct.ID).Scan(&durableText, &durableForwarded); e != nil || durableText != source.Text || !durableForwarded {
		t.Fatalf("durable forward changed: %q %v %v", durableText, durableForwarded, e)
	}
	if e = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=ANY($1::bigint[])", []int64{direct.ID, group.ID}).Scan(&count); e != nil || count != len(data.Messages)+2 {
		t.Fatalf("forward duplicate or lost rows: %d %v", count, e)
	}
}
