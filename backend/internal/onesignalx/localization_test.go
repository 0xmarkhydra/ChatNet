package onesignalx

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPushCatalogCoverage(t *testing.T) {
	keys := []string{"safety.safe", "safety.help", "security.new_device", "notification.generic", "notification.locked", "message", "message.image", "message.video", "message.audio", "message.file", "friend.request", "friend.accepted", "group.member.added", "group.member.removed", "group.activity", "group.reminder", "conversation.created", "call.audio", "call.video", "call.invite", "call.reminder", "push.test", "post.mention", "post.comment", "post.reply", "post.reaction", "post.repost", "event_reminder", "event_changed", "event_cancelled", "travel_invite", "travel_accepted", "travel_stage_changed", "order.pending_confirmation", "order.confirmed", "order.shipping", "order.received", "order.cancelled"}
	for _, key := range keys {
		variants, ok := pushText[key]
		if !ok {
			t.Fatal("missing catalog key", key)
		}
		for i, locale := range pushLocales {
			if strings.TrimSpace(variants[i]) == "" {
				t.Fatal("missing translation", key, locale)
			}
			for _, token := range []string{"{0}", "{1}"} {
				if strings.Count(variants[i], token) != strings.Count(variants[0], token) {
					t.Fatal("placeholder mismatch", key, locale)
				}
			}
			n := LocalizeNotification(Notification{Title: "Group name", MessageKey: key, Args: []string{"literal username", "2026-12-24"}}, locale)
			if n.Title != "Group name" || strings.Contains(n.Body, "{0}") || strings.Contains(n.Body, "{1}") || n.Body == "" {
				t.Fatal("render", key, locale, n)
			}
		}
	}
	for _, raw := range []string{"", "auto", "invalid", "fr"} {
		if normalizePushLocale(raw) != "en" {
			t.Fatal("fallback", raw)
		}
	}
	n := LocalizeNotification(Notification{Title: "Tên nhóm", MessageKey: "travel_stage_changed", Args: []string{"@name{1}%", "2026-12-24"}}, "ja")
	if !strings.Contains(n.Body, "@name{1}%") || n.Title != "Tên nhóm" {
		t.Fatal("user-provided text changed", n)
	}
	raw := LocalizeNotification(Notification{Title: "Tên", Body: "raw user message"}, "ko")
	if raw.Body != "raw user message" {
		t.Fatal("user text changed")
	}
}

func TestPushLocaleIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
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
	locales := []string{"vi", "en", "zh", "ja", "ko", "", "vi", "ja"}
	var users []int64
	var subs []string
	for i, locale := range locales {
		name := fmt.Sprintf("locale_fixture_%d_%d", time.Now().UnixNano(), i)
		var id int64
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		users = append(users, id)
		sub := fmt.Sprintf("00000000-0000-4000-8000-%012x", id)
		subs = append(subs, sub)
		if _, err = db.Exec(ctx, "INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1,$2)", sub, id); err != nil {
			t.Fatal(err)
		}
		if locale != "" {
			if _, err = db.Exec(ctx, "INSERT INTO user_preferences(user_id,app_locale) VALUES($1,$2)", id, locale); err != nil {
				t.Fatal(err)
			}
		}
		if i >= 6 {
			p := DefaultPreferences()
			if i == 6 {
				p.ShowPreview = false
			} else {
				now := time.Now().UTC()
				p.QuietHours = QuietHours{true, now.Add(-time.Hour).Format("15:04"), now.Add(time.Hour).Format("15:04"), "UTC"}
			}
			if _, err = SavePreferences(ctx, db, id, p, nil, nil); err != nil {
				t.Fatal(err)
			}
		}
	}
	type payload struct {
		IDs                []string `json:"include_subscription_ids"`
		Headings, Contents map[string]string
		Data               map[string]any
	}
	got := map[string]payload{}
	requests := 0
	client := New("fixture", "fixture")
	client.http = &http.Client{Transport: capturePushTransport(func(r *http.Request) (*http.Response, error) {
		var v payload
		if err := json.NewDecoder(r.Body).Decode(&v); err != nil {
			return nil, err
		}
		requests++
		for _, id := range v.IDs {
			if _, ok := got[id]; ok {
				t.Fatal("duplicate push", id)
			}
			got[id] = v
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader("{}")), Header: make(http.Header)}, nil
	})}
	const name = "Tên Nguyễn {1}%"
	n := Notification{Title: "Group Ω", MessageKey: "friend.request", Args: []string{name}, Data: map[string]any{"type": "friend.request", "userId": int64(42), "senderName": name}}
	if err = client.SendForUsers(ctx, db, users, FriendRequests, n); err != nil {
		t.Fatal(err)
	}
	if len(got) != 7 || requests != 6 {
		t.Fatalf("recipients %d requests %d", len(got), requests)
	}
	for i := 0; i < 6; i++ {
		locale := normalizePushLocale(locales[i])
		expected := LocalizeNotification(n, locale)
		v, ok := got[subs[i]]
		if !ok || v.Headings["en"] != n.Title || v.Contents["en"] != expected.Body || !strings.Contains(v.Contents["en"], name) {
			t.Fatal("wrong locale", i, v)
		}
		code := locale
		if code == "zh" {
			code = "zh-Hans"
		}
		if v.Contents[code] != expected.Body || v.Headings[code] != n.Title {
			t.Fatal("provider locale key", i, v)
		}
	}
	if v, ok := got[subs[6]]; !ok || v.Contents["en"] != pushText["notification.generic"][1] || v.Contents["vi"] != v.Contents["en"] || v.Headings["en"] != "ChatNet" || strings.Contains(v.Contents["en"], name) || v.Data["senderName"] != nil {
		t.Fatal("hidden preview leaked", v)
	}
	if _, ok := got[subs[7]]; ok {
		t.Fatal("quiet hours recipient sent")
	}
	got = map[string]payload{}
	security := Notification{Title: "ChatNet", MessageKey: "security.new_device"}
	if err = client.SendForUsers(ctx, db, []int64{users[7]}, SecurityActivity, security); err != nil {
		t.Fatal(err)
	}
	if v, ok := got[subs[7]]; !ok || v.Contents["ja"] != LocalizeNotification(security, "ja").Body {
		t.Fatal("security warning suppressed during quiet hours", v)
	}
	if got, err := LoadPushLocale(ctx, db, users[5]); err != nil || got != "en" {
		t.Fatal("default locale", got, err)
	}
}
