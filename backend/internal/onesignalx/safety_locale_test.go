package onesignalx

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSafetyPushLocaleIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	create := func() int64 {
		t.Helper()
		name := fmt.Sprintf("safety_locale_%d", time.Now().UnixNano())
		var id int64
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&id); e != nil {
			t.Fatal(e)
		}
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id) })
		return id
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	type payload struct {
		IDs      []string `json:"include_subscription_ids"`
		Contents map[string]string
		Headings map[string]string
		Key      string `json:"idempotency_key"`
		Data     map[string]any
	}
	var got payload
	c := New("fixture", "fixture")
	c.http = &http.Client{Transport: capturePushTransport(func(r *http.Request) (*http.Response, error) {
		got = payload{}
		if e := json.NewDecoder(r.Body).Decode(&got); e != nil {
			return nil, e
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"id":"fixture-accepted"}`)), Header: make(http.Header)}, nil
	})}
	for _, locale := range append(pushLocales[:], "auto") {
		sender, recipient := create(), create()
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", sender, recipient)
		exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,status,requested_safety,requested_location,receive_safety,accepted_at) VALUES($1,$2,$1,$2,'accepted',TRUE,FALSE,TRUE,NOW())", sender, recipient)
		sub := fmt.Sprintf("00000000-0000-4000-8000-%012x", recipient)
		exec("INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1,$2)", sub, recipient)
		exec("INSERT INTO user_preferences(user_id,app_locale) VALUES($1,$2)", recipient, locale)
		for _, kind := range []string{"safe", "help"} {
			var alert int64
			if e = db.QueryRow(ctx, "INSERT INTO safety_alerts(sender_id,client_id,fingerprint,kind) VALUES($1,$2,repeat('a',64),$2) RETURNING id", sender, kind).Scan(&alert); e != nil {
				t.Fatal(e)
			}
			exec("INSERT INTO safety_alert_recipients(alert_id,user_id,trusted_version,location_granted) SELECT $1,contact_id,version,FALSE FROM trusted_contacts WHERE owner_id=$2", alert, sender)
			key := fmt.Sprintf("fixture-%d", alert)
			if status := c.SendSafetyForUser(ctx, db, recipient, kind, alert, alert+1000, key); status != "accepted" {
				t.Fatal(locale, kind, status)
			}
			normalized := normalizePushLocale(locale)
			want := LocalizeNotification(Notification{MessageKey: "safety." + kind}, normalized).Body
			code := normalized
			if code == "zh" {
				code = "zh-Hans"
			}
			if len(got.IDs) != 1 || got.IDs[0] != sub || got.Key != key || got.Contents["en"] != want || got.Contents[code] != want || got.Headings[code] != "ChatNet" || want == "" {
				t.Fatal("invalid localized payload", locale, kind, got)
			}
			if want := map[string]any{"type": "safety.alert", "safetyAlertId": float64(alert), "notificationSource": "safety", "notificationId": float64(alert + 1000)}; !reflect.DeepEqual(got.Data, want) {
				t.Fatal("safety routing data", got.Data)
			}
			if normalized != "en" && want == pushText["safety."+kind][0] {
				t.Fatal("unexpected English fallback", locale, kind)
			}
		}
	}
}
