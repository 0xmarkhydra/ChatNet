package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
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

func TestSocialEventPrivateMatrixIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for i := 0; i < 2; i++ {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const secret = "event-management-fixture"
	var ids [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("ev_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		defer beginEventSessionFixture(t, ctx, rdb, ids[i], sid)()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name, ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	defer beginEventCreateRateFixture(t, ctx, rdb, ids[:])()
	var group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Fixture',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", group, ids[0])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerSocialEvents(mux)
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}

	const base = "/api/feed/events"
	start := time.Now().UTC().Add(48 * time.Hour).Format(time.RFC3339)
	city := "private-" + uuid.NewString()
	counts := func(actor int) [3]int {
		t.Helper()
		var c [3]int
		err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM social_events WHERE creator_id=$1), (SELECT count(*) FROM event_invitees i JOIN social_events e ON e.id=i.event_id WHERE e.creator_id=$1), (SELECT count(*) FROM social_event_rsvps r JOIN social_events e ON e.id=r.event_id WHERE e.creator_id=$1)`, ids[actor]).Scan(&c[0], &c[1], &c[2])
		if err != nil {
			t.Fatal(err)
		}
		return c
	}
	reject := func(actor int, body string, status int) {
		t.Helper()
		before := counts(actor)
		if b := req(actor, "POST", base, body, status); status == 400 && !strings.Contains(string(b), `"invalid event fields"`) {
			t.Fatalf("rejected create body: %s", b)
		}
		if after := counts(actor); after != before {
			t.Fatalf("rejected create changed rows: %v -> %v", before, after)
		}
	}
	create := func(extra string, status int) socialEvent {
		t.Helper()
		body := fmt.Sprintf(`{"title":"Private fixture","startsAt":%q,"city":%q%s}`, start, city, extra)
		if status != 201 {
			reject(0, body, status)
			return socialEvent{}
		}
		b := req(0, "POST", base, body, status)
		var e socialEvent
		if status == 201 {
			if err := json.Unmarshal(b, &e); err != nil {
				t.Fatal(err)
			}
		}
		return e
	}
	path := func(e socialEvent) string { return fmt.Sprintf("%s/%d", base, e.ID) }
	list := func(actor int, expected ...int64) {
		t.Helper()
		for _, suffix := range []string{"", "?city=" + city + "&limit=100"} {
			var items []socialEvent
			b := req(actor, "GET", base+suffix, "", 200)
			if suffix == "" {
				if err := json.Unmarshal(b, &items); err != nil {
					t.Fatal(err)
				}
			} else {
				var page struct{ Items []socialEvent }
				if err := json.Unmarshal(b, &page); err != nil {
					t.Fatal(err)
				}
				items = page.Items
			}
			want := map[int64]bool{}
			for _, id := range expected {
				want[id] = true
			}
			for _, e := range items {
				if e.City != city {
					continue
				}
				if !want[e.ID] {
					t.Fatalf("actor %d unexpected event %d (%s)", actor, e.ID, suffix)
				}
				delete(want, e.ID)
			}
			if len(want) != 0 {
				t.Fatalf("actor %d missing events %v (%s)", actor, want, suffix)
			}
		}
	}
	detail := func(actor int, e socialEvent) socialEvent {
		t.Helper()
		var v socialEvent
		if err := json.Unmarshal(req(actor, "GET", path(e), "", 200), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	deny := func(actor int, e socialEvent) {
		t.Helper()
		req(actor, "GET", path(e), "", 404)
		req(actor, "POST", path(e)+"/rsvp", `{"status":"going"}`, 404)
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", group, ids[1])
	privateRoute := base + "/private"
	req(0, "POST", privateRoute, fmt.Sprintf(`{"title":"Missing visibility","startsAt":%q}`, start), 400)
	req(0, "POST", privateRoute, fmt.Sprintf(`{"title":"Public denied","startsAt":%q,"visibility":"public"}`, start), 400)
	req(0, "POST", privateRoute, fmt.Sprintf(`{"title":"Past denied","startsAt":%q,"visibility":"private","inviteeIds":[%d]}`, time.Now().Add(-time.Hour).UTC().Format(time.RFC3339), ids[1]), 400)
	var privateEvent socialEvent
	if err := json.Unmarshal(req(0, "POST", privateRoute, fmt.Sprintf(`{"title":"Private route","startsAt":%q,"visibility":"private","inviteeIds":[%d]}`, start, ids[1]), 201), &privateEvent); err != nil || privateEvent.Visibility != "private" {
		t.Fatalf("private route response: %+v %v", privateEvent, err)
	}
	req(2, "GET", fmt.Sprintf("%s/%d", base, privateEvent.ID), "", 404)
	pub := create("", 201)
	req(1, "POST", base, fmt.Sprintf(`{"title":"Member denied","startsAt":%q,"conversationId":%d}`, start, group), 403)
	var memberEvent socialEvent
	if err := json.Unmarshal(req(1, "POST", base, fmt.Sprintf(`{"title":"Member event","startsAt":%q}`, start), 201), &memberEvent); err != nil {
		t.Fatal(err)
	}
	req(1, "PATCH", path(memberEvent), fmt.Sprintf(`{"conversationId":%d}`, group), 403)
	exec("UPDATE conversation_members SET role='admin' WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	req(1, "PATCH", path(memberEvent), fmt.Sprintf(`{"conversationId":%d}`, group), 200)
	groupCount := func(actor int, e socialEvent, want int) {
		t.Helper()
		got := 0
		if n := detail(actor, e).GroupMemberCount; n != nil {
			got = *n
		}
		if got != want {
			t.Fatalf("actor %d group member count %d, want %d", actor, got, want)
		}
	}
	groupCount(3, memberEvent, 2)
	exec("UPDATE conversation_members SET role='member' WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	// The creator no longer manages the group: only its members see the size.
	groupCount(3, memberEvent, 0)
	groupCount(0, memberEvent, 2)
	groupCount(1, memberEvent, 2)
	if pub.Visibility != "public" || pub.GoingCount != 1 {
		t.Fatal(pub)
	}
	detail(3, pub)
	private := create(fmt.Sprintf(`,"visibility":"private","conversationId":%d,"inviteeIds":[%d,%d,%d]`, group, ids[2], ids[2], ids[0]), 201)
	if detail(1, private).ConversationID == nil || detail(2, private).ConversationID != nil {
		t.Fatal("group disclosure")
	}
	groupCount(2, private, 2)
	groupCount(2, pub, 0)
	deny(3, private)
	only := create(fmt.Sprintf(`,"visibility":"private","inviteeIds":[%d]`, ids[2]), 201)
	detail(2, only)
	deny(1, only)
	var dedup int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM event_invitees WHERE event_id=$1", private.ID).Scan(&dedup); err != nil || dedup != 1 {
		t.Fatal("invite dedup", dedup, err)
	}
	list(0, pub.ID, private.ID, only.ID)
	list(1, pub.ID, private.ID)
	list(2, pub.ID, private.ID, only.ID)
	list(3, pub.ID)
	req(2, "POST", path(private)+"/rsvp", `{"status":"interested"}`, 200)
	var membership int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[2]).Scan(&membership); err != nil || membership != 0 {
		t.Fatal("unexpected membership", membership, err)
	}
	req(2, "POST", path(private)+"/rsvp", `{"status":"declined"}`, 200)
	create(`,"visibility":"private"`, 400)
	create(`,"visibility":"private","inviteeIds":[-1]`, 400)
	create(fmt.Sprintf(`,"inviteeIds":[%d]`, ids[2]), 400)
	create(`,"visibility":"private","inviteeIds":[9223372036854775807]`, 400)
	reject(2, fmt.Sprintf(`{"title":"Nonmember","startsAt":%q,"conversationId":%d}`, start, group), 403)
	req(1, "POST", path(private)+"/rsvp", `{"status":"going"}`, 200)
	req(1, "POST", path(private)+"/rsvp", `{"status":"going"}`, 200)
	if detail(0, private).GoingCount != 2 {
		t.Fatal("duplicate RSVP")
	}
	req(1, "POST", path(private)+"/rsvp", `{"status":"interested"}`, 200)
	if detail(0, private).InterestedCount != 1 {
		t.Fatal("interested count")
	}
	// A block hides the event from a group member and drops their RSVP from the count.
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		deny(1, private)
		deny(1, pub)
		list(1)
		if detail(0, private).InterestedCount != 0 {
			t.Fatal("blocked RSVP counted")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		list(1, pub.ID, private.ID)
		if detail(0, private).InterestedCount != 1 {
			t.Fatal("unblocked RSVP not counted")
		}
	}
	// Unblocking restores current access only: membership lost meanwhile stays lost.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1])
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[1])
	deny(1, private)
	if detail(0, private).InterestedCount != 0 {
		t.Fatal("revoked RSVP counted")
	}
	req(0, "PATCH", path(private), `{"location":"Changed"}`, 200)
	var n int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM social_event_notifications WHERE event_id=$1 AND user_id=$2", private.ID, ids[1]).Scan(&n); err != nil || n != 0 {
		t.Fatal(n, err)
	}
	list(1, pub.ID)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", group, ids[1])
	exec("INSERT INTO event_invitees(event_id,user_id) VALUES($1,$2)", private.ID, ids[1])
	if detail(1, private).ConversationID == nil {
		t.Fatal("invited member missing group ID")
	}
	list(1, pub.ID, private.ID)
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	if detail(1, private).ConversationID != nil {
		t.Fatal("former member sees group ID")
	}
	list(1, pub.ID, private.ID)
	req(1, "POST", path(private)+"/rsvp", `{"status":"going"}`, 200)
	exec("DELETE FROM event_invitees WHERE event_id=$1 AND user_id=$2", private.ID, ids[1])
	list(1, pub.ID)
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[0])
	req(0, "PATCH", path(private), `{"title":"Preserved"}`, 200)
	var linked int64
	if err := db.QueryRow(ctx, "SELECT conversation_id FROM social_events WHERE id=$1", private.ID).Scan(&linked); err != nil || linked != group {
		t.Fatal(linked, err)
	}
	req(0, "PATCH", path(private), `{"visibility":"public"}`, 400)
	req(0, "PATCH", path(private), `{"inviteeIds":[]}`, 400)
	for _, pair := range [][2]int64{{ids[0], ids[2]}, {ids[2], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		deny(2, private)
		deny(2, pub)
		list(2)
		create(fmt.Sprintf(`,"visibility":"private","inviteeIds":[%d,%d]`, ids[2], ids[3]), 400)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		detail(2, private)
		list(2, pub.ID, private.ID, only.ID)
	}
	exec("DELETE FROM conversations WHERE id=$1", group)
	list(0, pub.ID, private.ID, only.ID)
	list(1, pub.ID)
	list(2, pub.ID, private.ID, only.ID)
	list(3, pub.ID)
	if detail(2, private).Visibility != "private" {
		t.Fatal("deleted group changed visibility")
	}
	deny(3, private)
	exec("UPDATE social_events SET starts_at=NOW()-INTERVAL '1 minute' WHERE id=$1", private.ID)
	req(2, "POST", path(private)+"/rsvp", `{"status":"going"}`, 409)
	deny(3, private)

	// Two invitees blocking each other do not lose access.
	both := create(fmt.Sprintf(`,"visibility":"private","inviteeIds":[%d,%d]`, ids[2], ids[3]), 201)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[2], ids[3])
	detail(2, both)
	detail(3, both)
	req(2, "POST", path(both)+"/rsvp", `{"status":"going"}`, 200)
	req(3, "POST", path(both)+"/rsvp", `{"status":"going"}`, 200)
	req(3, "POST", path(both)+"/rsvp", `{"status":"declined"}`, 200)
	if detail(0, both).GoingCount != 2 {
		t.Fatal("declined count")
	}
	// Filter before limit, with 101 earlier inaccessible fixtures.
	filterCity := "filter-" + uuid.NewString()
	exec("INSERT INTO social_events(creator_id,title,starts_at,city,visibility) SELECT $1,'Hidden',NOW()+INTERVAL '1 day',$2,'private' FROM generate_series(1,101)", ids[0], filterCity)
	exec("UPDATE social_events SET city=$2 WHERE id=$1", both.ID, filterCity)
	var page struct{ Items []socialEvent }
	if err := json.Unmarshal(req(3, "GET", base+"?city="+filterCity, "", 200), &page); err != nil || len(page.Items) != 1 || page.Items[0].ID != both.ID {
		t.Fatal(page, err)
	}
	r := httptest.NewRequest("GET", path(both), nil).WithContext(ctx)
	w := httptest.NewRecorder()
	mux.ServeHTTP(w, r)
	if w.Code != 401 {
		t.Fatal(w.Code)
	}
	// A reminder with no eligible going recipient must not repeat.
	exec("UPDATE social_events SET starts_at=NOW()+INTERVAL '20 minutes' WHERE id=$1", both.ID)
	exec("DELETE FROM social_event_rsvps WHERE event_id=$1 AND user_id=$2", both.ID, ids[0])
	exec("DELETE FROM event_invitees WHERE event_id=$1", both.ID)
	for i := 0; i < 2; i++ {
		_, _, processed, err := s.dispatchSocialEventReminder(ctx)
		if err != nil || processed {
			t.Fatal("ineligible reminder processed", processed, err)
		}
	}

	// A closed pool simulates unavailable storage without stopping the shared database.
	broken, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	broken.Close()
	s.db = broken
	req(0, "POST", base, fmt.Sprintf(`{"title":"Unavailable","startsAt":%q}`, start), 503)
}
