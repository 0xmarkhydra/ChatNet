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
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type standardEventScenario struct {
	Version              int
	Actors, GroupMembers []string
	Blocks               [][2]string
	Events               []struct {
		Key, Title, Visibility  string
		StartHours              int
		Group, Upcoming, Cancel bool
		Invitees, VisibleTo     []string
	}
	RSVPs         []struct{ Event, Actor, Status string }
	Counts        map[string][2]int
	Notifications map[string][]string
	Revoked       struct {
		GroupMember, Invitee, Event       string
		VisibleTo, NotificationRecipients []string
		Counts                            [2]int
	}
}

func TestStandardEventScenarioIntegration(t *testing.T) {
	raw, e := os.ReadFile("testdata/standard-event-v1/scenario.json")
	if e != nil {
		t.Fatal(e)
	}
	var data standardEventScenario
	if e = json.Unmarshal(raw, &data); e != nil {
		t.Fatal(e)
	}
	if data.Version != 1 || len(data.Actors) != 6 || len(data.Events) != 7 || len(data.RSVPs) != 13 {
		t.Fatal("incomplete event scenario")
	}
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.NewWithConfig(ctx, cfg)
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
	const secret = "standard-event-fixture"
	marker := "qa_event_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:16]
	ids := map[string]int64{}
	tokens := map[string]string{}
	var group int64
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		if group != 0 {
			if _, e := db.Exec(cleanup, "DELETE FROM conversations WHERE id=$1", group); e != nil {
				t.Errorf("cleanup fixture group: %v", e)
			}
		}
		for _, uid := range ids {
			if _, e := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", uid); e != nil {
				t.Errorf("cleanup fixture actor: %v", e)
			}
		}
	}()
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var sessionKeys []string
	var rateStart int64
	rateKeys := func(start, end int64) []string {
		var keys []string
		for bucket := start; bucket <= end; bucket++ {
			for _, uid := range ids {
				keys = append(keys, fmt.Sprintf("chatnet:rate:feed:event-create:%d:%d", bucket, uid))
			}
		}
		return keys
	}
	// Keep actual limits intact until all scenario requests complete.
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		keys := sessionKeys
		if rateStart != 0 {
			keys = append(keys, rateKeys(rateStart, time.Now().Unix()/3600)...)
		}
		if len(keys) == 0 {
			return
		}
		if e := rdb.Del(cleanup, keys...).Err(); e != nil {
			t.Error(e)
			return
		}
		if n, e := rdb.Exists(cleanup, keys...).Result(); e != nil || n != 0 {
			t.Error("standard event fixture keys remain", e)
		}
	}()
	for _, a := range data.Actors {
		name := marker + "_" + a
		var uid int64
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", name+"@example.invalid", name, a).Scan(&uid); e != nil {
			t.Fatal(e)
		}
		ids[a] = uid
		sid := uuid.NewString()
		keys := []string{
			fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sid),
			fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sid),
		}
		if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
			t.Fatal("standard event session keys already exist", e)
		}
		sessionKeys = append(sessionKeys, keys...)
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", name, uid, sid)
		tokens[a], e = authx.Sign(secret, uid, name, a, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	bucket := time.Now().Unix() / 3600
	if n, e := rdb.Exists(ctx, rateKeys(bucket, bucket)...).Result(); e != nil || n != 0 {
		t.Fatal("standard event rate keys already exist", e)
	}
	rateStart = bucket
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','QA itinerary group',$1) RETURNING id", ids["owner"]).Scan(&group); e != nil {
		t.Fatal(e)
	}
	for _, a := range data.GroupMembers {
		role := "member"
		if a == "owner" {
			role = "owner"
		}
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", group, ids[a], role)
	}
	makeMux := func(pool *pgxpool.Pool) *http.ServeMux {
		return (&server{db: pool, redis: rdb, jwtSecret: secret}).routes()
	}
	mux := makeMux(db)
	call := func(actor, method, path string, body any, want int) []byte {
		t.Helper()
		b, e := json.Marshal(body)
		if e != nil {
			t.Fatal(e)
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(b)).WithContext(ctx)
		if body == nil {
			r = httptest.NewRequest(method, path, nil).WithContext(ctx)
		}
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s %s got %d want %d: %s", actor, method, path, w.Code, want, w.Body.String())
		}
		return w.Body.Bytes()
	}
	decode := func(b []byte, out any) {
		t.Helper()
		if e := json.Unmarshal(b, out); e != nil {
			t.Fatal(e)
		}
	}
	const base = "/api/feed/events"
	start := time.Now().UTC().Truncate(time.Second)
	events := map[string]socialEvent{}
	path := func(k string) string { return fmt.Sprintf("%s/%d", base, events[k].ID) }
	for _, v := range data.Events {
		when := start.Add(time.Duration(v.StartHours) * time.Hour)
		body := map[string]any{"title": v.Title, "visibility": v.Visibility, "startsAt": when, "endsAt": when.Add(time.Hour), "city": marker, "location": "QA · Điểm hẹn tổng hợp", "description": "Synthetic event"}
		if v.Group {
			body["conversationId"] = group
		}
		if len(v.Invitees) > 0 {
			list := []int64{ids["owner"]}
			for _, a := range v.Invitees {
				list = append(list, ids[a], ids[a])
			}
			body["inviteeIds"] = list
		}
		var got socialEvent
		if v.StartHours < 0 {
			// New events must start in the future. Seed historical fixture state
			// after asserting the API refuses a past creation.
			call("owner", "POST", base, body, 400)
			var historicalID int64
			if err := db.QueryRow(ctx, `INSERT INTO social_events(creator_id,title,description,location,starts_at,ends_at,city,visibility)
VALUES($1,$2,$3,$4,$5,$6,$7,$8) RETURNING id`, ids["owner"], v.Title, body["description"], body["location"], when, when.Add(time.Hour), marker, v.Visibility).Scan(&historicalID); err != nil {
				t.Fatal(err)
			}
			exec("INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going')", historicalID, ids["owner"])
			decode(call("owner", "GET", fmt.Sprintf("%s/%d", base, historicalID), nil, 200), &got)
		} else {
			decode(call("owner", "POST", base, body, 201), &got)
		}
		if got.ID <= 0 || got.Title != v.Title || got.Visibility != v.Visibility || !got.StartsAt.Equal(when) || got.EndsAt == nil || !got.EndsAt.Equal(when.Add(time.Hour)) || got.GoingCount != 1 || got.MyRSVP != "going" {
			t.Fatal("event projection", got)
		}
		if got.CreatedAt.IsZero() || got.Description != "Synthetic event" || got.Location != "QA · Điểm hẹn tổng hợp" ||
			got.City != marker || got.CreatorID != ids["owner"] {
			t.Fatal("new event did not preserve input fields", v.Key)
		}
		events[v.Key] = got
	}
	// Seed RSVP state through actual API before the two blocks take effect.
	for _, v := range data.RSVPs {
		b := map[string]string{"status": v.Status}
		call(v.Actor, "POST", path(v.Event)+"/rsvp", b, 200)
		call(v.Actor, "POST", path(v.Event)+"/rsvp", b, 200)
	}
	call("friend", "POST", path("public")+"/rsvp", map[string]string{"status": "interested"}, 200)
	call("friend", "POST", path("public")+"/rsvp", map[string]string{"status": "going"}, 200)
	for _, p := range data.Blocks {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[p[0]], ids[p[1]])
	}
	call("friend", "POST", base, map[string]any{"title": "not a group admin", "startsAt": start.Add(48 * time.Hour), "conversationId": group}, 403)
	call("owner", "POST", base, map[string]any{"title": "invalid date", "startsAt": start.Add(24 * time.Hour), "endsAt": start.Add(23 * time.Hour)}, 400)
	call("owner", "POST", base, map[string]any{"title": "private no audience", "startsAt": start.Add(24 * time.Hour), "visibility": "private"}, 400)
	call("owner", "POST", base, map[string]any{"title": "blocked invite", "startsAt": start.Add(24 * time.Hour), "visibility": "private", "inviteeIds": []int64{ids["blocked"]}}, 400)
	call("owner", "POST", base, map[string]any{"title": "reverse block invite", "startsAt": start.Add(24 * time.Hour), "visibility": "private", "inviteeIds": []int64{ids["reverse"]}}, 400)
	call("friend", "PATCH", path("public"), map[string]string{"title": "denied"}, 404)
	call("friend", "DELETE", path("public"), nil, 404)
	call("owner", "PATCH", path("mixed"), map[string]any{"inviteeIds": []int64{}}, 400)
	call("owner", "PATCH", path("group"), map[string]any{"conversationId": nil}, 400)
	for _, a := range []string{"blocked", "reverse"} {
		call(a, "POST", path("public")+"/rsvp", map[string]string{"status": "going"}, 404)
	}
	call("member", "POST", path("invite")+"/rsvp", map[string]string{"status": "going"}, 404)
	call("owner", "POST", path("past")+"/rsvp", map[string]string{"status": "going"}, 409)
	call("owner", "POST", path("public")+"/rsvp", map[string]string{"status": "invalid"}, 400)

	// Real Redis notification invalidations: barrier after each synchronous
	// handler proves absence as well as the expected recipient set.
	subs := map[string]*redis.PubSub{}
	for _, a := range data.Actors {
		sub := rdb.Subscribe(ctx, authx.UserChannel(ids[a]))
		defer sub.Close()
		deadline, stop := context.WithTimeout(ctx, 3*time.Second)
		_, e := sub.Receive(deadline)
		stop()
		if e != nil {
			t.Fatal(e)
		}
		subs[a] = sub
	}
	verifyFanout := func(label string, want []string) {
		t.Helper()
		barrier := marker + "-" + label + "-" + uuid.NewString()
		for _, a := range data.Actors {
			deadline, stop := context.WithTimeout(ctx, 3*time.Second)
			if e := rdb.Publish(deadline, authx.UserChannel(ids[a]), barrier).Err(); e != nil {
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
				var v struct{ Type string }
				if json.Unmarshal([]byte(evt.Payload), &v) == nil && v.Type == "feed.notification.updated" {
					seen++
				}
			}
			stop()
			n := 0
			if slices.Contains(want, a) {
				n = 1
			}
			if seen != n {
				t.Fatalf("fanout %s %s got %d want %d", label, a, seen, n)
			}
		}
	}
	verifyRows := func(key, kind string, want map[string]int) {
		t.Helper()
		rows, e := db.Query(ctx, "SELECT user_id,count(*) FROM social_event_notifications WHERE event_id=$1 AND kind=$2 GROUP BY user_id", events[key].ID, kind)
		if e != nil {
			t.Fatal(e)
		}
		defer rows.Close()
		seen := map[int64]bool{}
		for rows.Next() {
			var uid int64
			var n int
			if e = rows.Scan(&uid, &n); e != nil {
				t.Fatal(e)
			}
			ok := false
			for a, x := range want {
				if ids[a] == uid && x == n {
					ok = true
				}
			}
			if !ok || seen[uid] {
				t.Fatal("notification persisted recipient mismatch", key, uid, n)
			}
			seen[uid] = true
		}
		if e = rows.Err(); e != nil {
			t.Fatal(e)
		}
		for a, n := range want {
			if n != 0 && !seen[ids[a]] {
				t.Fatal("missing notification", key, a)
			}
		}
	}
	ones := func(actors []string) map[string]int {
		out := map[string]int{}
		for _, a := range actors {
			out[a] = 1
		}
		return out
	}
	for _, k := range []string{"public", "mixed"} {
		body := map[string]string{"location": "QA · Điểm hẹn thay đổi"}
		call("owner", "PATCH", path(k), body, 200)
		verifyFanout(k+"-change", data.Notifications[k])
		call("owner", "PATCH", path(k), body, 200)
		verifyFanout(k+"-no-op", nil)
		verifyRows(k, "event_changed", ones(data.Notifications[k]))
	}
	var cancelled, again socialEvent
	decode(call("owner", "DELETE", path("cancelled"), nil, 200), &cancelled)
	verifyFanout("cancel", data.Notifications["cancelled"])
	decode(call("owner", "DELETE", path("cancelled"), nil, 200), &again)
	verifyFanout("cancel-replay", nil)
	if cancelled.Status != "cancelled" || cancelled.CancelledAt == nil || again.CancelledAt == nil || !cancelled.CancelledAt.Equal(*again.CancelledAt) {
		t.Fatal("cancel not idempotent")
	}
	verifyRows("cancelled", "event_cancelled", ones(data.Notifications["cancelled"]))
	call("friend", "POST", path("cancelled")+"/rsvp", map[string]string{"status": "going"}, 409)
	call("owner", "PATCH", path("cancelled"), map[string]string{"title": "denied"}, 409)

	type centerItem struct {
		Source, Kind string
		ID, EventID  int64
		ReadAt       *time.Time
	}
	center := func(a string) []centerItem {
		t.Helper()
		var v struct {
			Items        []centerItem
			UnreadCounts map[string]int
		}
		decode(call(a, "GET", "/api/feed/notifications?limit=100", nil, 200), &v)
		unread := 0
		for _, n := range v.Items {
			if n.Source != "event" {
				t.Fatal("unexpected source", a, n)
			}
			if n.ReadAt == nil {
				unread++
			}
		}
		if v.UnreadCounts["all"] != unread {
			t.Fatal("center unread count mismatch", a, v)
		}
		return v.Items
	}
	checkCenter := func(a string, want map[int64]int) []centerItem {
		t.Helper()
		rows := center(a)
		seen := map[int64]int{}
		for _, n := range rows {
			seen[n.EventID]++
		}
		if len(seen) != len(want) {
			t.Fatalf("center event set %s got %v want %v", a, seen, want)
		}
		for id, n := range want {
			if seen[id] != n {
				t.Fatal("center notification count", a, id, seen[id], n)
			}
		}
		return rows
	}
	for _, a := range data.Actors {
		want := map[int64]int{}
		for _, k := range []string{"public", "mixed", "cancelled"} {
			if slices.Contains(data.Notifications[k], a) {
				want[events[k].ID] = 1
			}
		}
		checkCenter(a, want)
	}
	revokedNotices := map[string]int64{}
	for _, a := range []string{data.Revoked.GroupMember, data.Revoked.Invitee} {
		for _, n := range center(a) {
			if n.EventID == events[data.Revoked.Event].ID {
				revokedNotices[a] = n.ID
			}
		}
		if revokedNotices[a] <= 0 {
			t.Fatal("missing pre-revocation notice", a)
		}
	}
	var target int64
	for _, n := range center("friend") {
		if n.EventID == events["public"].ID {
			target = n.ID
		}
	}
	if target <= 0 {
		t.Fatal("missing read target")
	}
	mark := fmt.Sprintf("/api/feed/notifications/event/%d/read", target)
	call("stranger", "POST", mark, nil, 404)
	call("friend", "POST", mark, nil, 204)
	verifyFanout("read", []string{"friend"})
	var readAt time.Time
	for _, n := range center("friend") {
		if n.ID == target && n.ReadAt != nil {
			readAt = *n.ReadAt
		}
	}
	if readAt.IsZero() {
		t.Fatal("notice not marked read")
	}
	call("friend", "POST", mark, nil, 204)
	verifyFanout("read-replay", []string{"friend"})
	for _, n := range center("friend") {
		if n.ID == target && (n.ReadAt == nil || !n.ReadAt.Equal(readAt)) {
			t.Fatal("read replay changed timestamp")
		}
	}

	// Independent expected audience, exact detail counts and ordered cursor pages.
	checkAudience := func(revoked bool) {
		t.Helper()
		for _, a := range data.Actors {
			expectedUpcoming := []int64{}
			detailByID := make(map[int64]socialEvent, len(data.Events))
			for _, v := range data.Events {
				visible := slices.Contains(v.VisibleTo, a)
				counts := data.Counts[v.Key]
				if revoked {
					if v.Key == data.Revoked.Event {
						visible = slices.Contains(data.Revoked.VisibleTo, a)
						counts = data.Revoked.Counts
					}
					if v.Key == "group" && a == data.Revoked.GroupMember {
						visible = false
					}
				}
				if !visible {
					call(a, "GET", path(v.Key), nil, 404)
					continue
				}
				var got socialEvent
				decode(call(a, "GET", path(v.Key), nil, 200), &got)
				if got.ID != events[v.Key].ID || got.Title != v.Title || got.Visibility != v.Visibility || got.GoingCount != counts[0] || got.InterestedCount != counts[1] {
					t.Fatal("detail projection mismatch", a, v.Key, got)
				}
				expectedRSVP := ""
				if a == "owner" {
					expectedRSVP = "going"
				}
				for _, r := range data.RSVPs {
					if r.Event == v.Key && r.Actor == a {
						expectedRSVP = r.Status
					}
				}
				if got.MyRSVP != expectedRSVP || !got.StartsAt.Equal(events[v.Key].StartsAt) || got.CreatorID != ids["owner"] || got.City != marker {
					t.Fatal("event state mismatch", a, v.Key)
				}
				initial := events[v.Key]
				if got.Description != "Synthetic event" || got.CoverURL != initial.CoverURL ||
					!got.CreatedAt.Equal(initial.CreatedAt) || got.EndsAt == nil || initial.EndsAt == nil || !got.EndsAt.Equal(*initial.EndsAt) {
					t.Fatalf("event %s durable fields changed", v.Key)
				}
				if v.Cancel && (got.CancelledAt == nil || !got.CancelledAt.Equal(*cancelled.CancelledAt)) {
					t.Fatal("cancel timestamp lost")
				}
				location := "QA · Điểm hẹn tổng hợp"
				if v.Key == "public" || v.Key == "mixed" {
					location = "QA · Điểm hẹn thay đổi"
				}
				if revoked && v.Key == data.Revoked.Event {
					location = "QA · Điểm hẹn lần hai"
				}
				if got.Location != location {
					t.Fatal("event location lost", v.Key, got.Location)
				}
				if v.Group {
					isMember := slices.Contains(data.GroupMembers, a) && (!revoked || a != data.Revoked.GroupMember)
					if (got.ConversationID != nil) != isMember || (got.ConversationID != nil && *got.ConversationID != group) {
						t.Fatal("group ID exposure", a, v.Key)
					}
				}
				if v.Cancel != (got.Status == "cancelled") {
					t.Fatal("status mismatch", v.Key)
				}
				if v.Upcoming {
					expectedUpcoming = append(expectedUpcoming, got.ID)
					// GroupMemberCount is documented as detail-only.
					got.GroupMemberCount = nil
					detailByID[got.ID] = got
				}
			}
			// Manifest order is start time ascending with insertion ID as tie-breaker.
			cursor := ""
			seen := []int64{}
			for i := 0; i <= len(data.Events); i++ {
				q := base + "?limit=1&city=" + url.QueryEscape(marker)
				if cursor != "" {
					q += "&cursor=" + url.QueryEscape(cursor)
				}
				var page struct {
					Items      []socialEvent
					NextCursor *string
				}
				decode(call(a, "GET", q, nil, 200), &page)
				if len(page.Items) > 1 {
					t.Fatal("page exceeded limit")
				}
				for _, item := range page.Items {
					if expected, ok := detailByID[item.ID]; !ok || !reflect.DeepEqual(item, expected) {
						t.Fatalf("upcoming page differs from detail for event %d", item.ID)
					}
					seen = append(seen, item.ID)
				}
				if page.NextCursor == nil {
					break
				}
				if *page.NextCursor == cursor {
					t.Fatal("cursor did not advance")
				}
				cursor = *page.NextCursor
			}
			if !slices.Equal(seen, expectedUpcoming) {
				t.Fatal("upcoming cursor mismatch", a, seen, expectedUpcoming)
			}
			var legacy []socialEvent
			decode(call(a, "GET", base, nil, 200), &legacy)
			seen = nil
			for _, v := range legacy {
				if v.City == marker {
					if expected, ok := detailByID[v.ID]; !ok || !reflect.DeepEqual(v, expected) {
						t.Fatalf("legacy event list differs from detail for event %d", v.ID)
					}
					seen = append(seen, v.ID)
				}
			}
			if !slices.Equal(seen, expectedUpcoming) {
				t.Fatal("legacy upcoming mismatch", a, seen, expectedUpcoming)
			}
		}
	}
	checkAudience(false)
	// Feed currently has no invite-removal or group member mutation endpoint.
	// Arrange the cross-service revocation in the fixture, then test actual
	// event reads, writes, counts and existing inbox visibility.
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[data.Revoked.GroupMember])
	exec("DELETE FROM event_invitees WHERE event_id=$1 AND user_id=$2", events[data.Revoked.Event].ID, ids[data.Revoked.Invitee])
	for _, a := range []string{data.Revoked.GroupMember, data.Revoked.Invitee} {
		call(a, "POST", path(data.Revoked.Event)+"/rsvp", map[string]string{"status": "going"}, 404)
		call(a, "POST", fmt.Sprintf("/api/feed/notifications/event/%d/read", revokedNotices[a]), nil, 404)
	}
	call("owner", "PATCH", path(data.Revoked.Event), map[string]string{"location": "QA · Điểm hẹn lần hai"}, 200)
	verifyFanout("after-revoke", data.Revoked.NotificationRecipients)
	want := ones(data.Notifications["mixed"])
	for _, a := range data.Revoked.NotificationRecipients {
		want[a]++
	}
	verifyRows("mixed", "event_changed", want)

	reopened, e := pgxpool.NewWithConfig(ctx, cfg.Copy())
	if e != nil {
		t.Fatal(e)
	}
	defer reopened.Close()
	if e = database.Migrate(ctx, reopened); e != nil {
		t.Fatal(e)
	}
	mux = makeMux(reopened)
	checkAudience(true)
	// Re-read the persisted read timestamp and compare source-tagged pages.
	all := center("friend")
	expected := map[int64]bool{}
	foundRead := false
	for _, n := range all {
		expected[n.ID] = true
		if n.ID == target && n.ReadAt != nil && n.ReadAt.Equal(readAt) {
			foundRead = true
		}
	}
	if !foundRead {
		t.Fatal("read state lost across migration")
	}
	cursor := ""
	for i := 0; i <= len(all); i++ {
		q := "/api/feed/notifications?limit=1"
		if cursor != "" {
			q += "&cursor=" + url.QueryEscape(cursor)
		}
		var page struct {
			Items      []centerItem
			NextCursor *string
		}
		decode(call("friend", "GET", q, nil, 200), &page)
		if len(page.Items) > 1 {
			t.Fatal("notification page exceeded limit")
		}
		for _, n := range page.Items {
			if n.Source != "event" || !expected[n.ID] {
				t.Fatal("notification page mismatch", n)
			}
			delete(expected, n.ID)
		}
		if page.NextCursor == nil {
			break
		}
		if *page.NextCursor == cursor {
			t.Fatal("notification cursor repeated")
		}
		cursor = *page.NextCursor
	}
	if len(expected) != 0 {
		t.Fatal("missing paged notices", expected)
	}
	for _, a := range data.Actors {
		want := map[int64]int{}
		for _, k := range []string{"public", "cancelled"} {
			if slices.Contains(data.Notifications[k], a) {
				want[events[k].ID] = 1
			}
		}
		if slices.Contains(data.Revoked.NotificationRecipients, a) {
			want[events["mixed"].ID] = 2
		}
		checkCenter(a, want)
	}
	var count int
	for _, v := range []struct {
		query string
		want  int
	}{
		{"SELECT count(*) FROM social_events WHERE creator_id=$1", 7},
		{"SELECT count(*) FROM event_invitees i JOIN social_events e ON e.id=i.event_id WHERE e.creator_id=$1", 1},
		{"SELECT count(*) FROM social_event_rsvps r JOIN social_events e ON e.id=r.event_id WHERE e.creator_id=$1", 20},
		{"SELECT count(*) FROM social_event_notifications n JOIN social_events e ON e.id=n.event_id WHERE e.creator_id=$1", 8},
	} {
		if e = db.QueryRow(ctx, v.query, ids["owner"]).Scan(&count); e != nil || count != v.want {
			t.Fatalf("durable rows %s got %d want %d err=%v", v.query, count, v.want, e)
		}
	}

	// Equivalent wall-clock representations must not create a new event
	// revision. A real reschedule shifts paging order and the reminder version.
	eventID := events["public"].ID
	version := func() int {
		t.Helper()
		var v int
		if e := db.QueryRow(ctx, "SELECT reminder_version FROM social_events WHERE id=$1", eventID).Scan(&v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	participants := func() string {
		t.Helper()
		var raw string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
		 'rsvps',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY event_id,user_id),'[]') FROM social_event_rsvps r JOIN social_events e ON e.id=r.event_id WHERE e.creator_id=$1),
		 'invitees',(SELECT COALESCE(jsonb_agg(to_jsonb(i) ORDER BY event_id,user_id),'[]') FROM event_invitees i JOIN social_events e ON e.id=i.event_id WHERE e.creator_id=$1))::text`, ids["owner"]).Scan(&raw); e != nil {
			t.Fatal(e)
		}
		return raw
	}
	previousVersion, previousParticipants := version(), participants()
	initial := events["public"]
	tz := time.FixedZone("ICT", 7*60*60)
	call("owner", "PATCH", path("public"), map[string]any{"startsAt": initial.StartsAt.In(tz), "endsAt": initial.EndsAt.In(tz)}, 200)
	verifyFanout("equivalent-offset", nil)
	verifyRows("public", "event_changed", ones(data.Notifications["public"]))
	if version() != previousVersion || participants() != previousParticipants {
		t.Fatal("same instant changed event revision or participants")
	}
	newStart := start.Add(53*time.Hour + 123456*time.Microsecond)
	newEnd := newStart.Add(90 * time.Minute)
	var shifted socialEvent
	decode(call("owner", "PATCH", path("public"), map[string]any{"startsAt": newStart.In(tz), "endsAt": newEnd.In(tz)}, 200), &shifted)
	if shifted.ID != eventID || !shifted.CreatedAt.Equal(initial.CreatedAt) || !shifted.StartsAt.Equal(newStart) || shifted.EndsAt == nil || !shifted.EndsAt.Equal(newEnd) {
		t.Fatal("event time changed incorrectly", shifted)
	}
	verifyFanout("rescheduled", data.Notifications["public"])
	counts := map[string]int{}
	for _, actor := range data.Notifications["public"] {
		counts[actor] = 2
	}
	verifyRows("public", "event_changed", counts)
	call("owner", "PATCH", path("public"), map[string]any{"startsAt": newStart, "endsAt": newEnd}, 200)
	verifyFanout("rescheduled-replay", nil)
	verifyRows("public", "event_changed", counts)
	if version() != previousVersion+1 || participants() != previousParticipants {
		t.Fatal("reschedule changed participants or advanced version more than once")
	}
	events["public"] = shifted
	// Reorder the independent manifest using the known expected instants.
	slices.SortStableFunc(data.Events, func(a, b struct {
		Key, Title, Visibility  string
		StartHours              int
		Group, Upcoming, Cancel bool
		Invitees, VisibleTo     []string
	}) int {
		aTime, bTime := start.Add(time.Duration(a.StartHours)*time.Hour), start.Add(time.Duration(b.StartHours)*time.Hour)
		if a.Key == "public" {
			aTime = newStart
		}
		if b.Key == "public" {
			bTime = newStart
		}
		return aTime.Compare(bTime)
	})
	checkAudience(true)
	for _, actor := range []string{"owner", "friend", "stranger", "member"} {
		var got socialEvent
		decode(call(actor, "GET", path("public"), nil, 200), &got)
		if !got.StartsAt.Equal(newStart) || got.EndsAt == nil || !got.EndsAt.Equal(newEnd) {
			t.Fatal("reschedule projection mismatch", actor, got)
		}
	}
	foundRead = false
	for _, notice := range center("friend") {
		if notice.ID == target && notice.ReadAt != nil && notice.ReadAt.Equal(readAt) {
			foundRead = true
		}
	}
	if !foundRead {
		t.Fatal("reschedule lost earlier read timestamp")
	}
	// An optional end time survives old-client edits and can be explicitly
	// cleared. Retain the exact event, RSVP and notification rows on replay.
	call("owner", "PATCH", path("public"), map[string]any{"description": "Lịch trình 日本語 🌄"}, 200)
	verifyFanout("description-only", nil)
	verifyRows("public", "event_changed", counts)
	var edited socialEvent
	decode(call("owner", "GET", path("public"), nil, 200), &edited)
	if edited.EndsAt == nil || !edited.EndsAt.Equal(newEnd) || edited.Description != "Lịch trình 日本語 🌄" {
		t.Fatal("old-client edit lost optional end time or description")
	}
	call("owner", "PATCH", path("public"), map[string]any{"endsAt": nil}, 200)
	verifyFanout("clear-end", data.Notifications["public"])
	for _, actor := range data.Notifications["public"] {
		counts[actor]++
	}
	verifyRows("public", "event_changed", counts)
	if version() != previousVersion+1 || participants() != previousParticipants {
		t.Fatal("clearing end time changed start revision or participants")
	}
	snapshot := func(pool *pgxpool.Pool) string {
		t.Helper()
		var raw string
		if err := pool.QueryRow(ctx, `SELECT jsonb_build_object(
		 'event',(SELECT to_jsonb(e) FROM social_events e WHERE id=$1),
		 'rsvps',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY user_id),'[]') FROM social_event_rsvps r WHERE event_id=$1),
		 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM social_event_notifications n WHERE event_id=$1))::text`, eventID).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	before := snapshot(db)
	actors := []string{"owner", "friend", "stranger", "member"}
	details, inboxes := map[string][]byte{}, map[string][]byte{}
	for _, actor := range actors {
		details[actor] = call(actor, "GET", path("public"), nil, 200)
		inboxes[actor] = call(actor, "GET", "/api/feed/notifications?limit=100", nil, 200)
		var got socialEvent
		decode(details[actor], &got)
		if got.ID != eventID || got.EndsAt != nil || !got.StartsAt.Equal(newStart) || got.Description != edited.Description {
			t.Fatal("optional end-time projection mismatch", actor)
		}
	}
	call("owner", "PATCH", path("public"), map[string]any{"endsAt": nil}, 200)
	verifyFanout("clear-end-replay", nil)
	for i := 0; i < 2; i++ {
		if err := database.Migrate(ctx, reopened); err != nil {
			t.Fatal(err)
		}
	}
	mux = makeMux(reopened)
	if snapshot(reopened) != before {
		t.Fatal("optional end-time replay or migration changed durable data")
	}
	for _, actor := range actors {
		if !bytes.Equal(call(actor, "GET", path("public"), nil, 200), details[actor]) ||
			!bytes.Equal(call(actor, "GET", "/api/feed/notifications?limit=100", nil, 200), inboxes[actor]) {
			t.Fatal("event or inbox changed after migration replay", actor)
		}
	}
}
