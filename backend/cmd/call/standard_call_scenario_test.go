package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestStandardCallScenarioIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	var fixture struct {
		Version       int
		Actors        []string
		Conversations []struct {
			Key, Kind string
			Members   []string
		}
		Calls           []struct{ Key, Room, Media, Final string }
		ReminderMinutes int
	}
	raw, err := os.ReadFile("testdata/standard-call-v1/scenario.json")
	if err != nil || json.Unmarshal(raw, &fixture) != nil || fixture.Version != 1 || len(fixture.Actors) != 6 || len(fixture.Conversations) != 4 || len(fixture.Calls) != 4 {
		t.Fatal("invalid standard call manifest")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer func() { db.Close(); rdb.Close() }()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	secret := uuid.NewString()
	newServer := func() *server {
		return &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: secret, liveKitURL: "wss://rtc.example.invalid", liveKitAPIKey: "fixture-" + uuid.NewString(), liveKitAPISecret: uuid.NewString()}
	}
	s := newServer()
	mux := s.routes()
	type actor struct {
		id     int64
		access string
	}
	actors := map[string]actor{}
	rooms := map[string]int64{}
	callIDs := map[string]string{}
	sessionOwners := map[string]int64{}
	firstBucket := time.Now().Unix() / 60
	var ids, roomIDs []int64
	defer func() {
		for _, q := range []string{"DELETE FROM call_revocations WHERE conversation_id=ANY($1::bigint[])", "DELETE FROM conversations WHERE id=ANY($1::bigint[])"} {
			if _, err := db.Exec(context.Background(), q, roomIDs); err != nil {
				t.Error("synthetic call cleanup failed")
			}
		}
		if _, err := db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); err != nil {
			t.Error("synthetic account cleanup failed")
		}
		var keys []string
		for session, id := range sessionOwners {
			keys = append(keys, fmt.Sprintf("chatnet:auth:session:active:%d:%s", id, session), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", id, session))
		}
		lastBucket := time.Now().Unix() / 60
		for bucket := firstBucket; bucket <= lastBucket; bucket++ {
			for _, id := range ids {
				for _, scope := range []string{"call-create", "call-invite", "call-join", "call-translation-consent-grant"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:u:%d", scope, bucket, id))
				}
			}
		}
		if len(keys) > 0 {
			if e := rdb.Del(context.Background(), keys...).Err(); e != nil {
				t.Error("synthetic session and rate cleanup failed", e)
			}
		}
		for _, callID := range callIDs {
			for _, id := range ids {
				if err := rdb.Del(context.Background(), translationConsentKey(callID, id)).Err(); err != nil {
					t.Error("synthetic consent cleanup failed")
				}
			}
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i, role := range fixture.Actors {
		name := fmt.Sprintf("qa_call_%d_%d", time.Now().UnixNano(), i)
		var a actor
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,'!') RETURNING id", name+"@example.invalid", name).Scan(&a.id); err != nil {
			t.Fatal(err)
		}
		ids = append(ids, a.id)
		sid := uuid.NewString()
		sessionOwners[sid] = a.id
		exec("INSERT INTO auth_sessions(session_id,user_id,token_hash,expires_at) VALUES($1,$2,$3,NOW()+INTERVAL '1 hour')", sid, a.id, uuid.NewString())
		a.access, err = authx.Sign(secret, a.id, name, name, sid)
		if err != nil {
			t.Fatal("synthetic access issuance failed")
		}
		actors[role] = a
	}
	// The same owner on a second independently revocable authenticated device.
	var ownerName string
	if e := db.QueryRow(ctx, "SELECT username FROM users WHERE id=$1", actors["host"].id).Scan(&ownerName); e != nil {
		t.Fatal(e)
	}
	secondID := uuid.NewString()
	sessionOwners[secondID] = actors["host"].id
	exec("INSERT INTO auth_sessions(session_id,user_id,token_hash,expires_at) VALUES($1,$2,$3,NOW()+INTERVAL '1 hour')", secondID, actors["host"].id, uuid.NewString())
	secondToken, e := authx.Sign(secret, actors["host"].id, ownerName, ownerName, secondID)
	if e != nil {
		t.Fatal(e)
	}
	actors["host-second"] = actor{id: actors["host"].id, access: secondToken}
	for _, spec := range fixture.Conversations {
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,$2,$3) RETURNING id", spec.Kind, "QA call "+spec.Key, actors["host"].id).Scan(&id); err != nil {
			t.Fatal(err)
		}
		rooms[spec.Key] = id
		roomIDs = append(roomIDs, id)
		for _, role := range spec.Members {
			membership := "member"
			if role == "host" {
				membership = "owner"
			} else if role == "contact" && spec.Kind == "group" {
				membership = "admin"
			}
			exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", id, actors[role].id, membership)
		}
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($2,$3)", actors["blocker"].id, actors["host"].id, actors["blocked"].id)
	// Subscribe to all six independent channels; a barrier sent on the same Redis
	// server after the HTTP handler returns makes both missing and extra events observable.
	channels := map[string]string{}
	var subscribed []string
	for _, role := range fixture.Actors {
		ch := authx.UserChannel(actors[role].id)
		channels[ch] = role
		subscribed = append(subscribed, ch)
	}
	sub := rdb.Subscribe(ctx, subscribed...)
	defer sub.Close()
	for range subscribed {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	msgs := sub.Channel()
	eventChecks := 0
	events := func(callID, kind string, roles ...string) {
		t.Helper()
		marker := uuid.NewString()
		if err := rdb.Publish(ctx, subscribed[0], marker).Err(); err != nil {
			t.Fatal(err)
		}
		want := map[string]bool{}
		for _, role := range roles {
			want[role] = true
		}
		seen := map[string]bool{}
		for {
			select {
			case <-ctx.Done():
				t.Fatal("Redis event barrier timeout")
			case m := <-msgs:
				if m == nil {
					t.Fatal("Redis subscription closed")
				}
				if m.Payload == marker {
					if len(seen) != len(want) {
						t.Fatalf("event %s recipients=%d want=%d", kind, len(seen), len(want))
					}
					eventChecks += len(fixture.Actors)
					return
				}
				var event callEvent
				role := channels[m.Channel]
				if json.Unmarshal([]byte(m.Payload), &event) != nil || event.CallID != callID || event.Type != kind || !want[role] || seen[role] || strings.Contains(m.Payload, `"roomName"`) || strings.Contains(m.Payload, `"token"`) {
					t.Fatalf("unexpected or private call event for role %s", role)
				}
				seen[role] = true
			}
		}
	}
	checks := 0
	request := func(role, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, "/api/calls"+path, strings.NewReader(body)).WithContext(ctx)
		if role != "" {
			req.Header.Set("Authorization", "Bearer "+actors[role].access)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		checks++
		if w.Code != want {
			t.Fatalf("%s %s role=%s status=%d want=%d", method, path, role, w.Code, want)
		}
		return w.Body.Bytes()
	}
	decode := func(data []byte, target any) {
		t.Helper()
		if json.Unmarshal(data, target) != nil {
			t.Fatal("invalid call response JSON")
		}
	}
	createBody := func(room, media string) string {
		return fmt.Sprintf(`{"conversationId":%d,"mediaType":%q}`, rooms[room], media)
	}
	for _, room := range []string{"incoming-block", "outgoing-block"} {
		request("host", "POST", "", createBody(room, "audio"), 403)
	}
	request("late-member", "POST", "", createBody("group", "video"), 403)
	request("", "GET", "/current", "", 401)
	specs := map[string]struct{ Key, Room, Media, Final string }{}
	for _, spec := range fixture.Calls {
		specs[spec.Key] = spec
	}
	create := func(key string, roles ...string) string {
		t.Helper()
		spec := specs[key]
		data := request("host", "POST", "", createBody(spec.Room, spec.Media), 201)
		var c callSession
		decode(data, &c)
		if c.ID == "" || c.Status != "ringing" || c.ConversationID != rooms[spec.Room] || c.MediaType != spec.Media || bytes.Contains(data, []byte(`"roomName"`)) {
			t.Fatal("invalid or private call creation response")
		}
		callIDs[key] = c.ID
		events(c.ID, "call.created", roles...)
		return c.ID
	}
	action := func(role, id, action, body string, want int) []byte {
		return request(role, "POST", "/"+id+"/"+action, body, want)
	}
	current := func(role string, ids ...string) {
		t.Helper()
		var v []callView
		decode(request(role, "GET", "/current", "", 200), &v)
		if len(v) != len(ids) {
			t.Fatalf("current calls for %s count=%d want=%d", role, len(v), len(ids))
		}
		for _, id := range ids {
			found := false
			for _, item := range v {
				if item.ID == id {
					found = true
				}
			}
			if !found {
				t.Fatal("missing current call")
			}
		}
	}
	join := func(role, id string, recipients ...string) {
		t.Helper()
		var v struct {
			CallID, Token, RoomName, ParticipantIdentity string
			E2EERequired                                 bool
		}
		decode(action(role, id, "join", "", 200), &v)
		if v.CallID != id || v.Token == "" || v.RoomName == "" || v.ParticipantIdentity != participantIdentity(actors[role].id) || !v.E2EERequired {
			t.Fatal("invalid scoped media credential contract")
		}
		events(id, "call.updated", recipients...)
	}
	snapshot := func(id string) string {
		t.Helper()
		var out string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'call',(SELECT to_jsonb(c) FROM call_sessions c WHERE id=$1),
 'participants',(SELECT jsonb_agg(to_jsonb(p) ORDER BY user_id) FROM call_participants p WHERE call_id=$1),
 'revocations',(SELECT jsonb_agg(to_jsonb(r) ORDER BY id) FROM call_revocations r WHERE call_id=$1))::text`, id).Scan(&out); e != nil {
			t.Fatal(e)
		}
		return out
	}
	views := func(id string) []string {
		t.Helper()
		out := make([]string, 0, 9)
		for _, role := range fixture.Actors {
			out = append(out, string(request(role, "GET", "/current", "", 200)))
		}
		out = append(out, string(request("host-second", "GET", "/current", "", 200)), string(request("host", "GET", "/history?limit=100", "", 200)), string(request("host", "GET", "/"+id+"/participants", "", 200)))
		if string(request("host", "GET", "/current", "", 200)) != out[6] {
			t.Fatal("owner devices disagree")
		}
		return out
	}
	fault := func(id, table, change, predicate string, attempt func()) {
		t.Helper()
		before, beforeViews := snapshot(id), views(id)
		ident := "call_lifecycle_fixture_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture lifecycle commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, change, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		attempt()
		if snapshot(id) != before || !slices.Equal(views(id), beforeViews) {
			t.Fatal("failed lifecycle commit changed durable rows or account views")
		}
		events(id, "")
	}
	faultRevocation := func(id, reason string, attempt func()) {
		t.Helper()
		fault(id, "call_revocations", "INSERT", fmt.Sprintf("NEW.call_id='%s' AND NEW.reason='%s'", id, reason), attempt)
	}
	job := func(id, reason, role string) {
		t.Helper()
		var n int
		if e := db.QueryRow(ctx, "SELECT count(*) FROM call_revocations WHERE call_id=$1 AND reason=$2 AND target_user_id=$3 AND processed_at IS NULL", id, reason, actors[role].id).Scan(&n); e != nil || n != 1 {
			t.Fatalf("durable revocation job count=%d: %v", n, e)
		}
	}
	answered := create("answered", "host", "contact")
	current("contact", answered)
	request("host", "POST", "", createBody("direct", "video"), 409)
	events(answered, "")
	action("late-member", answered, "join", "", 404)
	// Admitting a fresh join deletes old consent fail-closed; it must not
	// issue a media token or change another participant if COMMIT fails.
	pendingConsent := translationConsentKey(answered, actors["contact"].id)
	activeConsent := translationConsentKey(answered, actors["host"].id)
	for _, key := range []string{pendingConsent, activeConsent} {
		if e := rdb.Set(ctx, key, "granted", 5*time.Minute).Err(); e != nil {
			t.Fatal(e)
		}
	}
	expiry, e := rdb.PExpireTime(ctx, activeConsent).Result()
	if e != nil || expiry <= 0 {
		t.Fatal("active consent expiry unavailable", e)
	}
	fault(answered, "call_participants", "UPDATE", fmt.Sprintf("NEW.call_id='%s' AND NEW.user_id=%d AND NEW.joined_at IS NOT NULL", answered, actors["contact"].id), func() {
		data := action("contact", answered, "join", "", 503)
		if bytes.Contains(data, []byte(`"token"`)) || bytes.Contains(data, []byte(`"roomName"`)) {
			t.Fatal("failed join issued media credentials")
		}
	})
	if n, e := rdb.Exists(ctx, pendingConsent).Result(); e != nil || n != 0 {
		t.Fatal("stale join consent remained", e)
	}
	if v, e := rdb.Get(ctx, activeConsent).Result(); e != nil || v != "granted" {
		t.Fatal("active host consent changed", e)
	}
	if v, e := rdb.PExpireTime(ctx, activeConsent).Result(); e != nil || v != expiry {
		t.Fatal("active host consent expiry changed", e)
	}
	join("contact", answered, "host", "contact")
	faultRevocation(answered, "call_finished", func() { action("contact", answered, "leave", "", 500) })
	action("contact", answered, "leave", "", 200)
	job(answered, "call_finished", "host")
	events(answered, "call.ended", "host", "contact")
	current("host")
	current("contact")
	declined := create("declined", "host", "contact")
	faultRevocation(declined, "call_finished", func() { action("contact", declined, "decline", "", 503) })
	action("contact", declined, "decline", "", 200)
	events(declined, "call.ended", "host", "contact")
	job(declined, "call_finished", "host")
	afterDecline := snapshot(declined)
	action("contact", declined, "decline", "", 200)
	events(declined, "")
	if snapshot(declined) != afterDecline {
		t.Fatal("repeated decline changed durable state")
	}
	action("contact", declined, "join", "", 409)
	reminderPath := "/" + declined + "/reminder"
	request("host", "PUT", reminderPath, "", 409)
	var reminder struct {
		DueAt  time.Time
		CallID string
	}
	decode(request("contact", "PUT", reminderPath, fmt.Sprintf(`{"minutes":%d}`, fixture.ReminderMinutes), 200), &reminder)
	if reminder.CallID != declined || time.Until(reminder.DueAt) < 14*time.Minute || time.Until(reminder.DueAt) > 16*time.Minute {
		t.Fatal("invalid reminder schedule")
	}
	request("late-member", "DELETE", reminderPath, "", 200)
	missed := create("missed", "host", "contact")
	action("host", missed, "end", "", 200)
	events(missed, "call.ended", "host", "contact")
	group := create("group", "host", "contact", "member")
	participants := func(role, id string, want map[int64]string) {
		t.Helper()
		var items []participant
		decode(request(role, "GET", "/"+id+"/participants", "", 200), &items)
		if len(items) != len(want) {
			t.Fatal("participant list cardinality mismatch")
		}
		seen := map[int64]bool{}
		for _, item := range items {
			if expected, ok := want[item.UserID]; !ok || expected != item.Role || seen[item.UserID] {
				t.Fatal("participant list role or privacy mismatch")
			}
			seen[item.UserID] = true
		}
	}
	groupRoles := map[int64]string{actors["host"].id: "host", actors["contact"].id: "cohost", actors["member"].id: "participant"}
	participants("host", group, groupRoles)
	request("late-member", "GET", "/"+group+"/participants", "", 403)
	current("blocker")
	current("blocked")
	current("late-member")
	action("blocker", group, "join", "", 403)
	action("blocked", group, "join", "", 403)
	action("late-member", group, "join", "", 404)
	invite := func(role, target string, want int) []byte {
		return action(role, group, "invite", fmt.Sprintf(`{"userIds":[%d]}`, actors[target].id), want)
	}
	invite("host", "late-member", 403)
	invite("member", "late-member", 403)
	join("contact", group, "host", "contact", "member")
	join("member", group, "host", "contact", "member")
	action("member", group, "end", "", 403)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", rooms["group"], actors["late-member"].id)
	action("late-member", group, "join", "", 403)
	invite("host", "blocker", 403)
	invite("host", "blocked", 403)
	invite("host", "late-member", 200)
	events(group, "call.created", "late-member")
	groupRoles[actors["late-member"].id] = "participant"
	participants("contact", group, groupRoles)
	invite("host", "late-member", 200)
	events(group, "")
	current("late-member", group)
	join("late-member", group, "host", "contact", "member", "late-member")
	consentPath := "/" + group + "/translation-consent"
	settingsPath := "/translation/settings"
	var preferences callTranslationSettings
	decode(request("member", "PUT", settingsPath, `{"autoStart":true,"targetLanguage":"ko","audioOutput":"speaker"}`, 200), &preferences)
	if !preferences.AutoStart || preferences.TargetLanguage != "ko" || preferences.AudioOutput != "speaker" {
		t.Fatal("settings not saved")
	}
	consent := func(role, method, body string, allow bool) {
		t.Helper()
		var v map[string]bool
		decode(request(role, method, consentPath, body, 200), &v)
		if got, ok := v["allowed"]; !ok || got != allow || len(v) != 1 {
			t.Fatal("consent not independently scoped")
		}
	}
	consent("member", "GET", "", false)
	consent("member", "POST", `{"allowed":true}`, true)
	consent("contact", "GET", "", false)
	request("blocker", "POST", consentPath, `{"allowed":true}`, 403)
	consent("member", "POST", `{"allowed":false}`, false)
	faultRevocation(group, "participant_left", func() { action("member", group, "leave", "", 500) })
	action("member", group, "leave", "", 200)
	events(group, "call.updated", "host", "contact", "member", "late-member")
	job(group, "participant_left", "member")
	current("member")
	request("member", "POST", consentPath, `{"allowed":true}`, 403)
	faultRevocation(group, "call_finished", func() { action("host-second", group, "end", "", 500) })
	action("contact", group, "end", "", 200)
	events(group, "call.ended", "host", "contact", "member", "late-member")
	job(group, "call_finished", "host")
	afterEnd := snapshot(group)
	action("host", group, "end", "", 200)
	events(group, "")
	if snapshot(group) != afterEnd {
		t.Fatal("repeated end changed durable state")
	}
	for _, role := range fixture.Actors {
		current(role)
	}
	// Force an equal created_at boundary on the three fixture direct calls.
	exec("UPDATE call_sessions SET created_at=$1 WHERE id=ANY($2::varchar[])", time.Now().Add(-time.Hour).UTC().Truncate(time.Microsecond), []string{answered, declined, missed})
	// Read the durable metadata using the existing participant-state queries.
	durableCalls := map[string]callSession{}
	for key, id := range callIDs {
		var stored callSession
		stored.ID = id
		var count, left, joined, denied int
		if err := db.QueryRow(ctx, `SELECT c.conversation_id,c.created_by,c.media_type,c.status,c.created_at,c.started_at,c.ended_at,count(p.user_id),count(p.left_at),count(p.joined_at),count(p.declined_at) FROM call_sessions c JOIN call_participants p ON p.call_id=c.id WHERE c.id=$1 GROUP BY c.id`, id).Scan(&stored.ConversationID, &stored.CreatedBy, &stored.MediaType, &stored.Status, &stored.CreatedAt, &stored.StartedAt, &stored.EndedAt, &count, &left, &joined, &denied); err != nil {
			t.Fatal(err)
		}
		wantCount, wantJoined, wantDenied := 2, 1, 0
		switch key {
		case "answered":
			wantJoined = 2
		case "declined":
			wantDenied = 1
		case "group":
			wantCount = 4
			wantJoined = 4
		}
		spec := specs[key]
		if stored.ConversationID != rooms[spec.Room] || stored.CreatedBy != actors["host"].id || stored.MediaType != spec.Media || stored.Status != spec.Final || stored.CreatedAt.IsZero() || stored.EndedAt == nil || count != wantCount || left != count || joined != wantJoined || denied != wantDenied {
			t.Fatalf("durable call state mismatch %s", key)
		}
		durableCalls[id] = stored
	}
	type entry struct {
		callSession
		Joined, Declined, Missed, IsGroup bool
		ParticipantCount                  int
		DurationSeconds                   *int64
	}
	type page struct {
		Calls        []entry
		MissedCount  int
		NextBefore   *time.Time
		NextBeforeID *string
	}
	sameTime := func(a, b *time.Time) bool {
		return a == nil && b == nil || a != nil && b != nil && a.Equal(*b)
	}
	decodeHistory := func(data []byte) page {
		t.Helper()
		var v page
		if bytes.Contains(data, []byte(`"roomName"`)) || bytes.Contains(data, []byte(`"token"`)) {
			t.Fatal("history leaked media credentials")
		}
		decode(data, &v)
		seen := map[string]bool{}
		for _, item := range v.Calls {
			if seen[item.ID] {
				t.Fatal("duplicate history call")
			}
			seen[item.ID] = true
			stored, ok := durableCalls[item.ID]
			if !ok || item.ConversationID != stored.ConversationID || item.CreatedBy != stored.CreatedBy || item.MediaType != stored.MediaType || item.Status != stored.Status || !item.CreatedAt.Equal(stored.CreatedAt) || !sameTime(item.StartedAt, stored.StartedAt) || !sameTime(item.EndedAt, stored.EndedAt) {
				t.Fatal("history metadata differs from durable call")
			}
			var seconds int64
			if item.Joined && stored.StartedAt != nil && stored.EndedAt.After(*stored.StartedAt) {
				seconds = int64(stored.EndedAt.Sub(*stored.StartedAt) / time.Second)
			}
			if item.DurationSeconds == nil || *item.DurationSeconds != seconds {
				t.Fatal("history duration differs from durable call")
			}
		}
		return v
	}
	history := func(role, query string) page {
		t.Helper()
		return decodeHistory(request(role, "GET", "/history"+query, "", 200))
	}
	query := fmt.Sprintf("?conversationId=%d&limit=1", rooms["direct"])
	wantIDs := []string{answered, declined, missed}
	sort.Sort(sort.Reverse(sort.StringSlice(wantIDs)))
	for i, id := range wantIDs {
		p := history("contact", query)
		if len(p.Calls) != 1 || p.Calls[0].ID != id || p.MissedCount != 1 {
			t.Fatal("stable history page mismatch")
		}
		item := p.Calls[0]
		expectedParticipants := 1
		if id == answered {
			expectedParticipants = 2
		}
		if item.Joined != (id == answered) || item.Declined != (id == declined) || item.Missed != (id == missed) || item.IsGroup || item.ParticipantCount != expectedParticipants {
			t.Fatal("history flags mismatch")
		}
		if i == len(wantIDs)-1 {
			if p.NextBefore != nil || p.NextBeforeID != nil {
				t.Fatal("extra history page")
			}
			break
		}
		if p.NextBefore == nil || p.NextBeforeID == nil || !p.NextBefore.Equal(item.CreatedAt) || *p.NextBeforeID != item.ID {
			t.Fatal("history cursor differs from page boundary")
		}
		query = fmt.Sprintf("?conversationId=%d&limit=1&before=%s&beforeId=%s", rooms["direct"], url.QueryEscape(p.NextBefore.Format(time.RFC3339Nano)), url.QueryEscape(*p.NextBeforeID))
	}
	if p := history("contact", "?missed=true"); len(p.Calls) != 1 || p.Calls[0].ID != missed {
		t.Fatal("missed filter mismatch")
	}
	snapshots := map[string][]byte{}
	for _, role := range fixture.Actors {
		snapshots[role] = request(role, "GET", "/history?limit=100", "", 200)
		p := decodeHistory(snapshots[role])
		if role == "host" && len(p.Calls) != len(durableCalls) {
			t.Fatal("owner history missing durable calls")
		}
	}
	for _, role := range []string{"blocker", "blocked"} {
		if p := history(role, "?limit=100"); len(p.Calls) != 0 {
			t.Fatal("excluded actor received call history")
		}
	}
	// Real migration replay, a new database pool, Redis client and route mux.
	fresh, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	db.Close()
	db = fresh
	sub.Close()
	rdb.Close()
	rdb = redis.NewClient(&redis.Options{Addr: addr})
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	s = newServer()
	mux = s.routes()
	for _, role := range fixture.Actors {
		if got := request(role, "GET", "/history?limit=100", "", 200); !bytes.Equal(got, snapshots[role]) {
			t.Fatalf("history changed after migration replay for %s", role)
		}
		current(role)
	}
	var restored callTranslationSettings
	decode(request("member", "GET", settingsPath, "", 200), &restored)
	if restored != preferences {
		t.Fatal("translation preferences lost")
	}
	decode(request("contact", "GET", settingsPath, "", 200), &restored)
	if restored != defaultCallTranslationSettings() {
		t.Fatal("cross-account preferences leak")
	}
	var due time.Time
	var cancelled *time.Time
	if err := db.QueryRow(ctx, "SELECT due_at,cancelled_at FROM call_callback_reminders WHERE call_id=$1 AND user_id=$2", declined, actors["contact"].id).Scan(&due, &cancelled); err != nil || !due.Equal(reminder.DueAt) || cancelled != nil {
		t.Fatal("reminder lost or changed by foreign actor")
	}
	request("contact", "DELETE", reminderPath, "", 200)
	if err := db.QueryRow(ctx, "SELECT cancelled_at FROM call_callback_reminders WHERE call_id=$1 AND user_id=$2", declined, actors["contact"].id).Scan(&cancelled); err != nil || cancelled == nil {
		t.Fatal("reminder cancellation not durable")
	}
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", rooms["group"], actors["late-member"].id)
	request("late-member", "GET", "/"+group, "", 404)
	if p := history("late-member", "?limit=100"); len(p.Calls) != 0 {
		t.Fatal("removed member retained history access")
	}
	if p := history("host", "?limit=100"); len(p.Calls) != 4 {
		t.Fatal("owner history lost")
	}
	t.Logf("standard call: %d HTTP checks, %d Redis recipient observations, 6 actors, 4 calls, exact history across migration replay", checks, eventChecks)
}
