package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestDetailedGroupPermissionsIntegration(t *testing.T) {
	url, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if url == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	if err := database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
	secret := "synthetic-test-only"
	stamp := time.Now().UnixNano()
	var users [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range users {
		n := fmt.Sprintf("gpolicy_%d_%d", stamp, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, n+"@example.invalid", n).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], err = authx.Sign(secret, users[i], n, n)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room, direct, msg int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','test',$1) RETURNING id`, users[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`, directKey(users[0], users[2]), users[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	for i, role := range []string{"owner", "admin", "member"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, users[i], role)
	}
	for _, id := range []int64{users[0], users[2]} {
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", direct, id)
	}
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'pin me') RETURNING id", room, users[0]).Scan(&msg); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"PATCH /api/messages/{id}":                                   s.editMessage,
		"DELETE /api/messages/{id}":                                  s.deleteMessage,
		"GET /api/conversations/{id}/community":                      s.getCommunityProfile,
		"PATCH /api/conversations/{id}/community":                    s.patchCommunityProfile,
		"DELETE /api/conversations/{id}/invites/{inviteId}":          s.revokeGroupInvite,
		"POST /api/conversations/{id}/activities":                    s.createGroupActivity,
		"PUT /api/conversations/{id}/activities/{activityId}/pin":    s.setGroupActivityPin,
		"DELETE /api/conversations/{id}/activities/{activityId}/pin": s.setGroupActivityPin,
		"POST /api/conversations/{id}/activities/{activityId}/vote":  s.voteGroupActivity,
		"PATCH /api/conversations/{id}/channels/{channelId}":         s.updateGroupChannel,
		"DELETE /api/conversations/{id}/channels/{channelId}":        s.deleteGroupChannel,
		"GET /api/conversations/{id}/channels/{channelId}/avatar":    s.channelAvatarCapability,
		"PUT /api/conversations/{id}/channels/{channelId}/avatar":    s.updateChannelAvatar,
		"PUT /api/conversations/{id}/members/{userId}/nickname":      s.setGroupNickname,
		"GET /api/conversations/{id}/group-settings":                 s.getGroupSettings,
		"PATCH /api/conversations/{id}/group-settings":               s.patchGroupSettings,
		"PATCH /api/conversations/{id}":                              s.updateGroup,
		"PUT /api/conversations/{id}/avatar":                         s.updateGroupAvatar,
		"POST /api/conversations/{id}/invites":                       s.createGroupInvite,
		"POST /api/conversations/{id}/channels":                      s.createGroupChannel,
		"POST /api/conversations/{id}/messages":                      s.createMessage,
		"PUT /api/messages/{id}/pin":                                 s.setMessagePin,
		"DELETE /api/messages/{id}/pin":                              s.setMessagePin,
		"POST /api/conversations/{id}/scheduled-messages":            s.scheduleMessage,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	base := fmt.Sprintf("/api/conversations/%d", room)
	settings := base + "/group-settings"
	req := func(actor int, method, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, r)
		if rec.Code != want {
			t.Fatalf("%d %s %s: %d want %d: %s", actor, method, path, rec.Code, want, rec.Body.String())
		}
		return rec
	}
	var initial groupGovernanceSettings
	if err := json.Unmarshal(req(2, "GET", settings, "", 200).Body.Bytes(), &initial); err != nil {
		t.Fatal(err)
	}
	if initial.WhoCanSend != "everyone" || initial.WhoCanPin != "everyone" || initial.WhoCanInvite != "admins" || initial.WhoCanEditInfo != "admins" || initial.WhoCanCreateChannel != "owner" {
		t.Fatalf("defaults %+v", initial)
	}
	req(1, "PATCH", settings, `{"whoCanSend":"owner"}`, 403)
	req(2, "PATCH", settings, `{"whoCanSend":"owner"}`, 403)
	req(3, "GET", settings, "", 403)
	req(0, "PATCH", settings, `{"whoCanSend":"invalid"}`, 400)
	req(0, "PATCH", settings, `{"whoCanSend":"everyone","whoCanEditInfo":"everyone","whoCanInvite":"everyone","whoCanPin":"everyone","whoCanCreateChannel":"everyone"}`, 200)
	req(0, "PATCH", settings, `{"adminCanInvite":true,"adminCanEditInfo":true,"adminCanApprove":true,"requireApproval":false}`, 200)
	var after groupGovernanceSettings
	if err := json.Unmarshal(req(0, "GET", settings, "", 200).Body.Bytes(), &after); err != nil || after.WhoCanInvite != "everyone" || after.WhoCanEditInfo != "everyone" || after.WhoCanCreateChannel != "everyone" {
		t.Fatalf("legacy patch lost setting: %+v %v", after, err)
	}
	pending, err := s.createScheduledMessage(ctx, room, users[2], scheduleMessageInput{Text: "later", ClientID: fmt.Sprintf("pending-%d", stamp), SendAt: time.Now().Add(time.Hour)})
	if err != nil {
		t.Fatal(err)
	}
	for _, policy := range []string{"owner", "admins", "everyone"} {
		payload := fmt.Sprintf(`{"whoCanSend":%q,"whoCanEditInfo":%q,"whoCanInvite":%q,"whoCanPin":%q,"whoCanCreateChannel":%q}`, policy, policy, policy, policy, policy)
		req(0, "PATCH", settings, payload, 200)
		for actor := range users {
			allowed := actor == 0 || (actor == 1 && policy != "owner") || (actor == 2 && policy == "everyone")
			status := func(ok int) int {
				if allowed {
					return ok
				}
				return 403
			}
			req(actor, "PATCH", base, `{"name":"renamed"}`, status(200))
			req(actor, "PUT", base+"/avatar", `{"attachment":null}`, status(200))
			req(actor, "POST", base+"/invites", `{"expiresInHours":1}`, status(201))
			req(actor, "POST", base+"/channels", fmt.Sprintf(`{"name":"%s-%d"}`, policy, actor), status(201))
			req(actor, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, msg), status(201))
			pin := fmt.Sprintf("/api/messages/%d/pin", msg)
			req(actor, "PUT", pin, "", status(200))
			req(actor, "DELETE", pin, "", status(200))
			req(actor, "POST", base+"/scheduled-messages", fmt.Sprintf(`{"text":"later","clientId":"%s-%d-%d","sendAt":%q}`, policy, actor, stamp, time.Now().Add(time.Hour).UTC().Format(time.RFC3339Nano)), status(201))
		}
	}
	req(0, "PATCH", settings, `{"whoCanSend":"owner"}`, 200)
	exec("UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", pending.ID)
	id, _, processed, err := s.dispatchScheduledMessage(ctx)
	if err != nil || !processed || id != 0 {
		t.Fatalf("revoked scheduled message: %d %v %v", id, processed, err)
	}
	var state string
	if err := db.QueryRow(ctx, "SELECT state FROM scheduled_messages WHERE id=$1", pending.ID).Scan(&state); err != nil || state != "failed" {
		t.Fatalf("state %q %v", state, err)
	}
	// Review: three roles, policy matrix, no writes on denied operations.
	var editIDs [3]int64
	for actor := range editIDs {
		if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'before') RETURNING id", room, users[actor]).Scan(&editIDs[actor]); err != nil {
			t.Fatal(err)
		}
	}
	responseID := func(rec *httptest.ResponseRecorder, field string) int64 {
		t.Helper()
		var raw map[string]json.RawMessage
		var id int64
		if err := json.Unmarshal(rec.Body.Bytes(), &raw); err != nil {
			t.Fatal(err)
		}
		if err := json.Unmarshal(raw[field], &id); err != nil || id <= 0 {
			t.Fatalf("missing %s: %v", field, err)
		}
		return id
	}
	countActivity := func() (int, int) {
		t.Helper()
		var a, e int
		if err := db.QueryRow(ctx, "SELECT (SELECT count(*) FROM group_activities WHERE conversation_id=$1),(SELECT count(*) FROM group_activity_events WHERE conversation_id=$1)", room).Scan(&a, &e); err != nil {
			t.Fatal(err)
		}
		return a, e
	}
	const poll = `{"kind":"poll","title":"test poll","options":["A","B"]}`
	const pinnedPoll = `{"kind":"poll","title":"test poll","options":["A","B"],"pin":true}`
	req(0, "PATCH", settings, `{"whoCanSend":"everyone","whoCanPin":"everyone","whoCanInvite":"everyone","whoCanEditInfo":"everyone"}`, 200)
	activityID := responseID(req(0, "POST", base+"/activities", poll, 201), "activityId")
	activityPin := fmt.Sprintf("%s/activities/%d/pin", base, activityID)
	for _, policy := range []string{"owner", "admins", "everyone"} {
		req(0, "PATCH", settings, fmt.Sprintf(`{"whoCanSend":%q,"whoCanPin":%q,"whoCanEditInfo":%q}`, policy, policy, policy), 200)
		for actor := range editIDs {
			allowed := actor == 0 || (actor == 1 && policy != "owner") || (actor == 2 && policy == "everyone")
			status := func(ok int) int {
				if allowed {
					return ok
				}
				return 403
			}
			exec("UPDATE messages SET text='before' WHERE id=$1", editIDs[actor])
			req(actor, "PATCH", fmt.Sprintf("/api/messages/%d", editIDs[actor]), `{"text":"after"}`, status(200))
			var text string
			if err := db.QueryRow(ctx, "SELECT text FROM messages WHERE id=$1", editIDs[actor]).Scan(&text); err != nil || (text == "after") != allowed {
				t.Fatalf("edit policy=%s actor=%d text=%q err=%v", policy, actor, text, err)
			}
			communityAllowed := actor == 0 || (actor == 1 && policy != "owner")
			var profile communityProfile
			if err := json.Unmarshal(req(actor, "GET", base+"/community", "", 200).Body.Bytes(), &profile); err != nil || profile.CanEdit != communityAllowed {
				t.Fatalf("community canEdit policy=%s actor=%d: %+v %v", policy, actor, profile, err)
			}
			exec("UPDATE conversations SET group_visibility='private',group_rules='before' WHERE id=$1", room)
			want := 403
			if communityAllowed {
				want = 200
			}
			req(actor, "PATCH", base+"/community", `{"description":"desc","topic":"topic","rules":"after","visibility":"public"}`, want)
			var visibility, rules string
			if err := db.QueryRow(ctx, "SELECT group_visibility,group_rules FROM conversations WHERE id=$1", room).Scan(&visibility, &rules); err != nil || (visibility == "public" && rules == "after") != communityAllowed {
				t.Fatalf("community mutation policy=%s actor=%d: %s %s %v", policy, actor, visibility, rules, err)
			}
			b, e := countActivity()
			req(actor, "POST", base+"/activities", poll, status(201))
			req(actor, "POST", base+"/activities", pinnedPoll, status(201))
			a, ee := countActivity()
			delta := 0
			if allowed {
				delta = 2
			}
			if a-b != delta || ee-e != delta {
				t.Fatalf("activity writes policy=%s actor=%d", policy, actor)
			}
			req(0, "DELETE", activityPin, "", 200)
			req(actor, "PUT", activityPin, "", status(200))
			var pinned bool
			if err := db.QueryRow(ctx, "SELECT pinned_at IS NOT NULL FROM group_activities WHERE id=$1", activityID).Scan(&pinned); err != nil || pinned != allowed {
				t.Fatalf("pin policy=%s actor=%d", policy, actor)
			}
			req(0, "PUT", activityPin, "", 200)
			req(actor, "DELETE", activityPin, "", status(200))
			if err := db.QueryRow(ctx, "SELECT pinned_at IS NOT NULL FROM group_activities WHERE id=$1", activityID).Scan(&pinned); err != nil || pinned == allowed {
				t.Fatalf("unpin policy=%s actor=%d", policy, actor)
			}
		}
	}
	// Separate send/pin policies, vote and recall intentionally unaffected.
	req(0, "PATCH", settings, `{"whoCanSend":"everyone","whoCanPin":"admins"}`, 200)
	b, e := countActivity()
	req(2, "POST", base+"/activities", pinnedPoll, 403)
	a, ee := countActivity()
	if a != b || ee != e {
		t.Fatal("denied pinned creation wrote rows")
	}
	req(2, "POST", base+"/activities", poll, 201)
	req(0, "PATCH", settings, `{"whoCanSend":"owner","whoCanPin":"everyone"}`, 200)
	req(2, "POST", base+"/activities", pinnedPoll, 403)
	req(2, "POST", fmt.Sprintf("%s/activities/%d/vote", base, activityID), `{"optionIndex":0}`, 200)
	req(2, "DELETE", fmt.Sprintf("/api/messages/%d", editIDs[2]), "", 200)
	req(0, "PATCH", settings, `{"whoCanInvite":"everyone"}`, 200)
	invitePath := func(actor int) string {
		id := responseID(req(actor, "POST", base+"/invites", `{"expiresInHours":1}`, 201), "id")
		return fmt.Sprintf("%s/invites/%d", base, id)
	}
	ownerInvite, adminInvite, memberInvite := invitePath(0), invitePath(1), invitePath(2)
	req(2, "DELETE", ownerInvite, "", 403)
	req(2, "DELETE", adminInvite, "", 403)
	req(2, "DELETE", memberInvite, "", 200)
	req(1, "DELETE", ownerInvite, "", 200)
	req(0, "DELETE", adminInvite, "", 200)
	req(1, "DELETE", invitePath(2), "", 200)
	req(0, "PATCH", settings, `{"whoCanInvite":"owner"}`, 200)
	req(1, "DELETE", invitePath(0), "", 403)
	// Further review: channel editing is not included in the everyone group-name policy.
	for _, policy := range []string{"owner", "admins", "everyone"} {
		req(0, "PATCH", settings, fmt.Sprintf(`{"whoCanEditInfo":%q}`, policy), 200)
		for actor := range editIDs {
			var channelID int64
			name := fmt.Sprintf("channel-review-%s-%d", policy, actor)
			if err := db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,avatar_ref) VALUES($1,$2,$3,'fixture-avatar') RETURNING id", room, name, users[0]).Scan(&channelID); err != nil {
				t.Fatal(err)
			}
			path := fmt.Sprintf("%s/channels/%d", base, channelID)
			allowed := actor == 0 || (actor == 1 && policy != "owner")
			want := 403
			if allowed {
				want = 200
			}
			req(actor, "PATCH", path, fmt.Sprintf(`{"name":%q}`, name+"-edited"), want)
			req(actor, "GET", path+"/avatar", "", want)
			req(actor, "PUT", path+"/avatar", `{"attachment":null}`, want)
			req(actor, "DELETE", path, "", want)
			var updated, avatar string
			var deleted bool
			if err := db.QueryRow(ctx, "SELECT name,avatar_ref,deleted_at IS NOT NULL FROM group_channels WHERE id=$1", channelID).Scan(&updated, &avatar, &deleted); err != nil {
				t.Fatal(err)
			}
			if allowed && (updated != name+"-edited" || avatar != "" || !deleted) {
				t.Fatalf("allowed channel mutation incomplete: %s actor=%d", policy, actor)
			}
			if !allowed && (updated != name || avatar != "fixture-avatar" || deleted) {
				t.Fatalf("denied channel mutation persisted: %s actor=%d", policy, actor)
			}
		}
	}
	// Repeated overlapping writes on the same poll and member exercise the lock order.
	votePath := fmt.Sprintf("%s/activities/%d/vote", base, activityID)
	nicknamePath := fmt.Sprintf("%s/members/%d/nickname", base, users[2])
	type requestResult struct {
		status int
		body   string
	}
	run := func(start <-chan struct{}, result chan<- requestResult, actor int, method, path, body string) {
		<-start
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, r)
		result <- requestResult{rec.Code, rec.Body.String()}
	}
	for i := 0; i < 24; i++ {
		for j, pair := range []struct {
			actor      int
			path, body string
		}{
			{2, nicknamePath, fmt.Sprintf(`{"nickname":"review-%d"}`, i)},
			{0, activityPin, ""},
		} {
			start := make(chan struct{})
			result := make(chan requestResult, 2)
			go run(start, result, 2, "POST", votePath, fmt.Sprintf(`{"optionIndex":%d}`, j))
			method := "PUT"
			if j == 1 && i%2 == 1 {
				method = "DELETE"
			}
			go run(start, result, pair.actor, method, pair.path, pair.body)
			close(start)
			for range 2 {
				if r := <-result; r.status != 200 {
					t.Fatalf("concurrent vote/%s iteration %d: %d %s", pair.path, i, r.status, r.body)
				}
			}
		}
	}
	// @all only overrides muted-message preferences if the sender has the current policy.
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, users[3])
	exec("INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications,mention_notifications) VALUES($1,$2,FALSE,TRUE)", room, users[3])
	var mutedUsername string
	if err := db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", users[3]).Scan(&mutedUsername); err != nil {
		t.Fatal(err)
	}
	candidates := []int64{users[3]}
	if initial.WhoCanMentionAll != "everyone" {
		t.Fatal("mention-all default changed")
	}
	req(0, "PATCH", settings, `{"whoCanMentionAll":"bad"}`, 400)
	req(1, "PATCH", settings, `{"whoCanMentionAll":"owner"}`, 403)
	req(2, "PATCH", settings, `{"whoCanMentionAll":"owner"}`, 403)
	for _, policy := range []string{"owner", "admins", "everyone"} {
		req(0, "PATCH", settings, fmt.Sprintf(`{"whoCanMentionAll":%q}`, policy), 200)
		var saved groupGovernanceSettings
		if err := json.Unmarshal(req(0, "PATCH", settings, `{"requireApproval":false}`, 200).Body.Bytes(), &saved); err != nil || saved.WhoCanMentionAll != policy {
			t.Fatal("legacy settings lost mention-all")
		}
		for actor := range editIDs {
			allowed := actor == 0 || (actor == 1 && policy != "owner") || (actor == 2 && policy == "everyone")
			out := s.groupPushRecipients(ctx, room, 0, users[actor], candidates, "@ALL!")
			if (len(out) == 1) != allowed {
				t.Fatalf("mention-all policy %s actor %d", policy, actor)
			}
			if len(s.groupPushRecipients(ctx, room, 0, users[actor], candidates, "@"+mutedUsername)) != 1 {
				t.Fatal("individual mention denied")
			}
			if len(s.groupPushRecipients(ctx, room, 0, users[actor], candidates, "regular message")) != 0 {
				t.Fatal("mute ignored")
			}
		}
	}
	// Scheduled text remains unchanged; policy is read when dispatch delivers it.
	req(0, "PATCH", settings, `{"whoCanSend":"everyone","whoCanMentionAll":"everyone"}`, 200)
	scheduled, err := s.createScheduledMessage(ctx, room, users[2], scheduleMessageInput{Text: "@all", ClientID: fmt.Sprintf("mention-all-%d", stamp), SendAt: time.Now().Add(time.Hour)})
	if err != nil {
		t.Fatal(err)
	}
	req(0, "PATCH", settings, `{"whoCanMentionAll":"owner"}`, 200)
	exec("UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", scheduled.ID)
	delivered, sender, processed, err := s.dispatchScheduledMessage(ctx)
	if err != nil || !processed || delivered == 0 || sender != users[2] {
		t.Fatalf("scheduled @all dispatch: %d %d %v %v", delivered, sender, processed, err)
	}
	message, err := s.loadMessage(ctx, delivered, sender)
	if err != nil || message.Text != "@all" {
		t.Fatal("mention denied or changed stored text")
	}
	if len(s.groupPushRecipients(ctx, room, message.ChannelID, sender, candidates, message.Text)) != 0 {
		t.Fatal("scheduled mention used stale permission")
	}
	var audited bool
	if err := db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM group_admin_audit WHERE conversation_id=$1 AND action='settings.updated' AND details->>'whoCanMentionAll'='owner')", room).Scan(&audited); err != nil || !audited {
		t.Fatal("mention-all audit missing")
	}
	req(2, "POST", fmt.Sprintf("/api/conversations/%d/messages", direct), `{"text":"direct unaffected"}`, 201)
}
