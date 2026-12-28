package onesignalx

import (
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"io"
	"net/http"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"
)

func TestNotificationPreferencesCategoryAndQuietHours(t *testing.T) {
	now := time.Date(2026, 12, 23, 16, 0, 0, 0, time.UTC) // 23:00 in Ho Chi Minh City
	categories := []Category{DirectMessages, GroupMessages, Calls, FriendRequests, PostActivity, TravelActivity, OrderActivity}
	p := DefaultPreferences()
	if !p.Valid() {
		t.Fatal("invalid defaults")
	}
	for _, c := range categories {
		if !p.allows(c, now) {
			t.Fatalf("default disables %s", c)
		}
	}
	for i, c := range categories {
		p = DefaultPreferences()
		flag := []*bool{&p.DirectMessages, &p.GroupMessages, &p.Calls, &p.FriendRequests, &p.PostActivity, &p.TravelActivity, &p.OrderActivity}[i]
		*flag = false
		for _, other := range categories {
			if p.allows(other, now) != (c != other) {
				t.Fatalf("toggle %s affected %s", c, other)
			}
		}
	}
	p = DefaultPreferences()
	p.QuietHours.Enabled = true
	for _, c := range categories {
		if p.allows(c, now) != (c == Calls) {
			t.Fatalf("quiet hours wrong for %s", c)
		}
	}
	for _, tc := range []struct {
		hour int
		want bool
	}{{14, true}, {15, false}, {16, false}, {23, false}, {0, true}, {1, true}} {
		at := time.Date(2026, 12, 23, tc.hour, 0, 0, 0, time.UTC)
		if got := p.allows(DirectMessages, at); got != tc.want {
			t.Errorf("UTC hour %d: got %v", tc.hour, got)
		}
	}
	if !p.allows(SecurityActivity, now) {
		t.Fatal("security warning suppressed during quiet hours")
	}
	p.Calls = false
	if p.allows(Calls, now) {
		t.Fatal("disabled call bypassed filter")
	}
	p.QuietHours.Start = "08:00"
	p.QuietHours.End = "17:00"
	if p.allows(GroupMessages, time.Date(2026, 12, 23, 5, 0, 0, 0, time.UTC)) || !p.allows(GroupMessages, now) {
		t.Fatal("same-day quiet hours")
	}
	p.QuietHours.TimeZone = "America/New_York"
	p.QuietHours.Start = "22:00"
	p.QuietHours.End = "07:00"
	if p.allows(PostActivity, time.Date(2026, 7, 1, 3, 0, 0, 0, time.UTC)) {
		t.Fatal("DST-aware zone incorrect")
	}
	for _, q := range []QuietHours{{true, "7:00", "09:00", "UTC"}, {true, "24:00", "09:00", "UTC"}, {false, "12:00", "09:60", "UTC"}, {true, "12:00", "09:00", "Invalid/Zone"}, {true, "12:00", "09:00", "Local"}} {
		p.QuietHours = q
		if p.Valid() {
			t.Fatalf("accepted invalid quiet hours %+v", q)
		}
	}
}

// Quiet hours use the traveler's selected wall clock, including skipped
// and repeated hours and offsets that are not whole hours.
func TestQuietHoursTravelTimeZoneBoundaries(t *testing.T) {
	for _, tc := range []struct {
		name, zone, start, end, now string
		allowed                     bool
	}{
		{"spring_before_start", "America/New_York", "01:30", "03:00", "2025-03-09T06:29:59Z", true},
		{"spring_exact_start", "America/New_York", "01:30", "03:00", "2025-03-09T06:30:00Z", false},
		{"spring_before_jump", "America/New_York", "01:30", "03:00", "2025-03-09T06:59:59Z", false},
		{"spring_after_jump", "America/New_York", "01:30", "03:00", "2025-03-09T07:00:00Z", true},
		{"fall_before_first_start", "America/New_York", "01:30", "02:00", "2025-11-02T05:29:59Z", true},
		{"fall_first_start", "America/New_York", "01:30", "02:00", "2025-11-02T05:30:00Z", false},
		{"fall_before_repeated_hour", "America/New_York", "01:30", "02:00", "2025-11-02T05:59:59Z", false},
		{"fall_repeated_hour", "America/New_York", "01:30", "02:00", "2025-11-02T06:00:00Z", true},
		{"fall_second_start", "America/New_York", "01:30", "02:00", "2025-11-02T06:30:00Z", false},
		{"fall_exact_end", "America/New_York", "01:30", "02:00", "2025-11-02T07:00:00Z", true},
		{"fractional_before_start", "Asia/Kathmandu", "22:30", "07:15", "2025-07-01T16:44:59Z", true},
		{"fractional_exact_start", "Asia/Kathmandu", "22:30", "07:15", "2025-07-01T16:45:00Z", false},
		{"fractional_before_end", "Asia/Kathmandu", "22:30", "07:15", "2025-07-02T01:29:59Z", false},
		{"fractional_exact_end", "Asia/Kathmandu", "22:30", "07:15", "2025-07-02T01:30:00Z", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			now, err := time.Parse(time.RFC3339, tc.now)
			if err != nil {
				t.Fatal(err)
			}
			p := DefaultPreferences()
			p.QuietHours = QuietHours{true, tc.start, tc.end, tc.zone}
			if !p.Valid() {
				t.Fatal("valid travel time zone rejected")
			}
			for _, category := range []Category{DirectMessages, GroupMessages, FriendRequests, PostActivity, TravelActivity, OrderActivity} {
				if p.allows(category, now) != tc.allowed {
					t.Fatalf("quiet hours mismatch for %s at %s", category, tc.now)
				}
			}
			if !p.allows(Calls, now) {
				t.Fatal("quiet hours unexpectedly disabled calls")
			}
		})
	}
}

func TestPrivateNotificationRemovesPreview(t *testing.T) {
	n := Notification{Title: "synthetic group", Body: "synthetic sender: private message", URL: "https://example.invalid/?conversation=1", Data: map[string]any{"type": "message", "conversationId": int64(1), "messageId": int64(2), "senderName": "synthetic sender", "text": "private message"}}
	private := privateNotification(n)
	want := map[string]any{"type": "message", "conversationId": int64(1), "messageId": int64(2)}
	if private.Title != "ChatNet" || private.Body == n.Body || private.URL != n.URL || !reflect.DeepEqual(private.Data, want) {
		t.Fatalf("private notification not redacted: %+v", private)
	}
	if len(n.Data) != 5 || n.Title != "synthetic group" {
		t.Fatal("original notification mutated")
	}

	for _, c := range []struct{ data, want map[string]any }{
		{map[string]any{"type": "event_updated", "eventId": int64(3), "title": "private event"}, map[string]any{"type": "event_updated", "eventId": int64(3)}},
		{map[string]any{"type": "travel_stage_changed", "tripId": "00000000-0000-4000-8000-000000000001", "tripOwnerId": int64(4), "stageDay": "2026-12-30"},
			map[string]any{"type": "travel_stage_changed", "tripId": "00000000-0000-4000-8000-000000000001", "tripOwnerId": int64(4)}},
		{map[string]any{"type": "order_status", "orderId": int64(5), "orderStatus": "shipping", "notificationSource": "order", "notificationId": int64(6)},
			map[string]any{"type": "order_status", "orderId": int64(5), "notificationSource": "order", "notificationId": int64(6)}},
	} {
		if got := privateNotification(Notification{Data: c.data}).Data; !reflect.DeepEqual(got, c.want) {
			t.Fatalf("private routing data = %v, want %v", got, c.want)
		}
	}
}

type capturePushTransport func(*http.Request) (*http.Response, error)

func (f capturePushTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestLockedConversationPushIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("requires isolated PostgreSQL")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var users [4]int64
	var subscriptions [4]string
	for i := range users {
		name := fmt.Sprintf("push_fixture_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		id := users[i]
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) })
		subscriptions[i] = fmt.Sprintf("00000000-0000-4000-8000-%012x", id)
		if _, err = db.Exec(ctx, "INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1,$2)", subscriptions[i], id); err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", users[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room) })
	for i, id := range users {
		if _, err = db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role,locked_at) VALUES($1,$2,'member',CASE WHEN $3::boolean THEN NOW() ELSE NULL END)`, room, id, i == 0 || i == 2); err != nil {
			t.Fatal(err)
		}
	}
	p := DefaultPreferences()
	p.ShowPreview = false
	if _, err = SavePreferences(ctx, db, users[2], p, &p.TravelActivity, &p.OrderActivity); err != nil {
		t.Fatal(err)
	}
	p.GroupMessages = false
	if _, err = SavePreferences(ctx, db, users[3], p, &p.TravelActivity, &p.OrderActivity); err != nil {
		t.Fatal(err)
	}
	type payload struct {
		IDs                []string `json:"include_subscription_ids"`
		Headings, Contents map[string]string
		URL                string `json:"web_url"`
		Data               map[string]any
	}
	got := map[string]payload{}
	c := New("fixture", "fixture")
	c.http = &http.Client{Transport: capturePushTransport(func(r *http.Request) (*http.Response, error) {
		var p payload
		if err := json.NewDecoder(r.Body).Decode(&p); err != nil {
			return nil, err
		}
		for _, id := range p.IDs {
			got[id] = p
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader("{}")), Header: make(http.Header)}, nil
	})}
	n := Notification{Title: "private group", Body: "private sender: content", URL: "https://example.invalid/?conversation=123", Data: map[string]any{"type": "message", "conversationId": room, "messageId": int64(1), "senderName": "private sender"}}
	for _, body := range []string{n.Body, "Scheduled message preview"} {
		n.Body = body
		clear(got)
		if err = c.SendForUsers(ctx, db, users[:], GroupMessages, n); err != nil {
			t.Fatal(err)
		}
		if len(got) != 3 {
			t.Fatalf("push recipients=%d", len(got))
		}
		for _, i := range []int{0, 2} {
			v, ok := got[subscriptions[i]]
			if !ok || v.Headings["en"] != "ChatNet" || v.Contents["en"] != "You have a new message." || v.URL != "" || len(v.Data) != 0 {
				t.Fatalf("locked push leaked or missing, actor=%d", i)
			}
		}
		v, ok := got[subscriptions[1]]
		if !ok || v.Headings["en"] != n.Title || v.Contents["en"] != n.Body || v.URL != n.URL {
			t.Fatal("open chat preview changed")
		}
	}
	// Travel notifications reuse the same account preferences, including quiet
	// hours and preview redaction, against real subscription rows and fake transport.
	for i, uid := range users {
		p := DefaultPreferences()
		switch i {
		case 0:
			p.TravelActivity = false
		case 2:
			p.ShowPreview = false
		case 3:
			now := time.Now().UTC()
			p.QuietHours = QuietHours{true, now.Add(-time.Hour).Format("15:04"), now.Add(time.Hour).Format("15:04"), "UTC"}
		}
		if _, err = SavePreferences(ctx, db, uid, p, &p.TravelActivity, &p.OrderActivity); err != nil {
			t.Fatal(err)
		}
	}
	clear(got)
	tn := Notification{Title: "Travel fixture", Body: "Private editor and day", Data: map[string]any{"type": "travel_stage_changed", "tripId": "private-trip", "stageDay": "2026-12-24"}}
	if err = c.SendForUsers(ctx, db, users[:], TravelActivity, tn); err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 {
		t.Fatalf("travel push recipients=%d", len(got))
	}
	if v, ok := got[subscriptions[1]]; !ok || v.Contents["en"] != tn.Body {
		t.Fatal("travel preview missing")
	}
	if v, ok := got[subscriptions[2]]; !ok || v.Contents["en"] == tn.Body || len(v.Data) != 2 || v.Data["type"] != "travel_stage_changed" || v.Data["tripId"] != "private-trip" {
		t.Fatal("hidden travel preview leaked", v)
	}
	p, err = LoadPreferences(ctx, db, users[0])
	if err != nil {
		t.Fatal(err)
	}
	p.OrderActivity = false
	if _, err = SavePreferences(ctx, db, users[0], p, nil, &p.OrderActivity); err != nil {
		t.Fatal(err)
	}
	clear(got)
	on := Notification{Title: "Synthetic private product", Body: "Synthetic product price 150", Data: map[string]any{"type": "order_status", "orderId": int64(42), "productName": "Synthetic product", "price": 150}}
	if err = c.SendForUsers(ctx, db, users[:], OrderActivity, on); err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 {
		t.Fatalf("order push recipients=%d", len(got))
	}
	if v, ok := got[subscriptions[1]]; !ok || v.Contents["en"] != on.Body {
		t.Fatal("order preview missing")
	}
	if v, ok := got[subscriptions[2]]; !ok || v.Contents["en"] == on.Body || v.Headings["en"] != "ChatNet" || len(v.Data) != 2 || v.Data["type"] != "order_status" || v.Data["orderId"] != float64(42) {
		t.Fatal("hidden order preview leaked", v)
	}
}
