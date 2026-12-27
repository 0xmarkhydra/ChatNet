package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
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

func TestGroupSettingsCommitRecoveryIntegration(t *testing.T) {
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
	const secret = "group-settings-recovery-fixture"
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
		name := fmt.Sprintf("policyfix_%d_%d", time.Now().UnixNano(), i)
		if e := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i] = session(ids[i], name)
		if i == 0 {
			tokens[4] = session(ids[i], name)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "admin", "member"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{
		"GET /api/conversations/{id}/group-settings":   s.getGroupSettings,
		"PATCH /api/conversations/{id}/group-settings": s.patchGroupSettings,
		"GET /api/conversations/{id}/invites":          s.listGroupInvites,
		"GET /api/conversations/{id}/avatar":           s.groupAvatarCapability,
		"POST /api/conversations/{id}/messages":        s.createMessage,
	} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
	}
	base := fmt.Sprintf("/api/conversations/%d", room)
	settings := base + "/group-settings"
	req := func(actor int, method, endpoint, body string, want int) string {
		t.Helper()
		r := httptest.NewRequest(method, endpoint, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor %d %s %s got %d want %d: %s", actor, method, endpoint, w.Code, want, w.Body.String())
		}
		return w.Body.String()
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
   'settings',(SELECT COALESCE(jsonb_agg(to_jsonb(gs)),'[]') FROM group_settings gs WHERE conversation_id=$1),
   'audit',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM group_admin_audit a WHERE conversation_id=$1),
   'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1))::text`, room).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	views := func() [5]string {
		t.Helper()
		var v [5]string
		for actor := range tokens {
			status := 200
			if actor == 3 {
				status = 403
			}
			v[actor] = req(actor, "GET", settings, "", status)
		}
		return v
	}
	matrix := func(inviteMember, editAdmin, sendMember bool) {
		t.Helper()
		for actor := 0; actor < 4; actor++ {
			invite, edit := 403, 403
			if actor == 0 || actor == 1 || actor == 2 && inviteMember {
				invite = 200
			}
			if actor == 0 || actor == 1 && editAdmin {
				edit = 200
			}
			if actor == 3 {
				edit = 404
			}
			req(actor, "GET", base+"/invites", "", invite)
			req(actor, "GET", base+"/avatar", "", edit)
			if actor < 3 {
				role, cfg, e := s.groupGovernance(ctx, room, ids[actor])
				if e != nil || groupPermission(role, cfg, "send") != (actor == 0 || sendMember) {
					t.Fatal("send policy mismatch", actor, e)
				}
			}
		}
	}
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	events := func(success bool) {
		t.Helper()
		seen := map[string]bool{}
		marker := "group-settings-fixture-" + uuid.NewString()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
			t.Fatal("fixture marker", n, e)
		}
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if m.Channel == channels[0] && m.Payload == marker {
				break
			}
			var event realtimeEvent
			allowed := m.Channel == channels[0] || m.Channel == channels[1] || m.Channel == channels[2]
			if !success || !allowed || seen[m.Channel] || json.Unmarshal([]byte(m.Payload), &event) != nil || event != (realtimeEvent{Type: "conversation.updated", ConversationID: room}) {
				t.Fatal("unexpected policy invalidation", m.Channel)
			}
			seen[m.Channel] = true
		}
		if success && len(seen) != 3 {
			t.Fatal("missing policy invalidations", len(seen))
		}
	}
	fault := func(table, operation, body string) {
		t.Helper()
		before, prior := snapshot(), views()
		ident := fmt.Sprintf("group_settings_commit_%d", room)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture policy commit failure'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		predicate := fmt.Sprintf("NEW.conversation_id=%d", room)
		if table == "group_admin_audit" {
			predicate += " AND NEW.action='settings.updated'"
		}
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, operation, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		req(0, "PATCH", settings, body, 500)
		events(false)
		if snapshot() != before || views() != prior {
			t.Fatal("failed settings commit changed policies/audit/views")
		}
	}
	matrix(false, true, true)
	const modern = `{"whoCanInvite":"everyone","whoCanEditInfo":"owner","whoCanSend":"owner","whoCanPin":"admins","requireApproval":true}`
	fault("group_settings", "INSERT", modern)
	matrix(false, true, true)
	fault("group_admin_audit", "INSERT", modern)
	matrix(false, true, true)
	req(4, "PATCH", settings, modern, 200)
	events(true)
	matrix(true, false, false)
	req(2, "POST", base+"/messages", `{"text":"forbidden"}`, 403)
	events(false)
	for _, actor := range []int{1, 2, 3} {
		req(actor, "PATCH", settings, `{"whoCanSend":"everyone"}`, 403)
	}
	events(false)
	const legacy = `{"adminCanInvite":true,"adminCanEditInfo":true,"adminCanApprove":false}`
	fault("group_settings", "UPDATE", legacy)
	matrix(true, false, false)
	fault("group_admin_audit", "INSERT", legacy)
	matrix(true, false, false)
	var got groupGovernanceSettings
	if e := json.Unmarshal([]byte(req(4, "PATCH", settings, legacy, 200)), &got); e != nil {
		t.Fatal(e)
	}
	events(true)
	matrix(true, true, false)
	if got.WhoCanInvite != "everyone" || got.WhoCanEditInfo != "admins" || got.WhoCanSend != "owner" || got.WhoCanPin != "admins" || !got.RequireApproval || got.AdminCanApprove {
		t.Fatal("legacy patch reset modern policies", got)
	}
	req(2, "POST", base+"/messages", `{"text":"still forbidden"}`, 403)
	events(false)
	final := views()
	if final[0] != final[4] {
		t.Fatal("owner devices disagree")
	}
	before := snapshot()
	req(0, "PATCH", settings, `{"whoCanInvite":"everyone","adminCanInvite":false}`, 400)
	events(false)
	if snapshot() != before || views() != final {
		t.Fatal("conflicting patch changed policies")
	}
	var audits int
	if e := db.QueryRow(ctx, "SELECT count(*) FROM group_admin_audit WHERE conversation_id=$1 AND action='settings.updated'", room).Scan(&audits); e != nil || audits != 2 {
		t.Fatal("expected two committed audits", audits, e)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before || views() != final {
		t.Fatal("migration replay changed policies")
	}
	matrix(true, true, false)
}
