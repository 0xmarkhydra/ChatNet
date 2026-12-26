package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type safetyMockTransport func(*http.Request) (*http.Response, error)

func (f safetyMockTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

func TestSafetyAlertsIntegration(t *testing.T) {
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
	var ids [5]int64
	var tokens [5]string
	exec := func(q string, a ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, a...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("safe_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("safety-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var mu sync.Mutex
	calls := map[string][]string{}
	notices := map[string]int64{}
	fail := true
	old := http.DefaultTransport
	http.DefaultTransport = safetyMockTransport(func(r *http.Request) (*http.Response, error) {
		mu.Lock()
		defer mu.Unlock()
		if r.URL.Host != "api.onesignal.com" {
			return nil, fmt.Errorf("unexpected mock host")
		}
		raw, e := io.ReadAll(r.Body)
		if e != nil {
			return nil, e
		}
		if strings.Contains(string(raw), "latitude") || strings.Contains(string(raw), "longitude") || strings.Contains(string(raw), "12.3456") {
			t.Error("coordinates in push")
		}
		var payload struct {
			Key  string   `json:"idempotency_key"`
			IDs  []string `json:"include_subscription_ids"`
			Data struct {
				NotificationSource string
				NotificationID     int64
			}
		}
		if json.Unmarshal(raw, &payload) != nil || payload.Key == "" || len(payload.IDs) != 1 || payload.Data.NotificationSource != "safety" {
			return nil, fmt.Errorf("invalid push payload")
		}
		sub := payload.IDs[0]
		notices[sub] = payload.Data.NotificationID
		calls[sub] = append(calls[sub], payload.Key)
		status, body := 200, `{"id":"fixture-accepted"}`
		if fail && strings.HasSuffix(sub, "0001") {
			status, body = 500, `{"errors":["fixture"]}`
		}
		return &http.Response{StatusCode: status, Body: io.NopCloser(strings.NewReader(body)), Header: make(http.Header)}, nil
	})
	defer func() { http.DefaultTransport = old }()
	s := &server{db: db, redis: rdb, push: onesignalx.New("fixture-app", "fixture-key")}
	mux := http.NewServeMux()
	mux.Handle("POST /api/chat/safety-alerts", authx.Middleware("safety-test", http.HandlerFunc(s.createSafetyAlert)))
	mux.Handle("GET /api/chat/safety-alerts/{id}", authx.Middleware("safety-test", http.HandlerFunc(s.getSafetyAlert)))
	call := func(actor int, method, path, body string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, code, w.Body.String())
		}
		return w.Body.Bytes()
	}
	post := func(body string, code int) safetyAlertResult {
		t.Helper()
		var x safetyAlertResult
		if e := json.Unmarshal(call(0, "POST", "/api/chat/safety-alerts", body, code), &x); e != nil {
			t.Fatal(e)
		}
		return x
	}
	if x := post(`{"clientId":"empty","kind":"safe"}`, 409); len(x.Recipients) != 0 || x.Status != "no_recipients" {
		t.Fatal(x)
	}
	call(0, "POST", "/api/chat/safety-alerts", `{"kind":"help"}`, 400)
	call(0, "POST", "/api/chat/safety-alerts", `{"clientId":"invalid","kind":"help","latitude":12,"longitude":13}`, 400)
	for i := 1; i <= 3; i++ {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[0], ids[i])
		if i == 3 {
			exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),TRUE,TRUE)", ids[0], ids[i])
			continue
		}
		exec("INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location,status,receive_safety,receive_location,accepted_at) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),TRUE,TRUE,'accepted',TRUE,$3,NOW())", ids[0], ids[i], i == 2)
		exec("INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1,$2)", fmt.Sprintf("00000000-0000-4000-8000-%012d", i), ids[i])
	}
	exec("INSERT INTO notification_preferences(user_id,direct_messages,quiet_enabled) VALUES($1,FALSE,TRUE)", ids[1])
	safe := post(`{"clientId":"quiet","kind":"safe"}`, 207)
	if safe.Recipients[0].PushStatus != "skipped" || safe.Recipients[1].PushStatus != "accepted" {
		t.Fatal(safe)
	}
	body := `{"clientId":"help","kind":"help","shareLocation":true,"latitude":12.3456,"longitude":45.6789}`
	x := post(body, 207)
	if len(x.Recipients) != 2 || x.Recipients[0].PushStatus != "unknown" || x.Recipients[1].PushStatus != "accepted" || x.Recipients[0].LocationShared || !x.Recipients[1].LocationShared {
		t.Fatal(x)
	}
	for i, sub := range []string{"00000000-0000-4000-8000-000000000001", "00000000-0000-4000-8000-000000000002"} {
		if notices[sub] != x.Recipients[i].NotificationID {
			t.Fatal("push names another notification", notices, x)
		}
	}
	path := fmt.Sprintf("/api/chat/safety-alerts/%d", x.ID)
	if strings.Contains(string(call(1, "GET", path, "", 200)), "coordinates") {
		t.Fatal("unauthorized coordinates")
	}
	if !strings.Contains(string(call(2, "GET", path, "", 200)), "12.3456") {
		t.Fatal("missing authorized coordinates")
	}
	call(3, "GET", path, "", 404)
	call(4, "GET", path, "", 404)
	y := post(body, 207)
	if y.ID != x.ID || y.Recipients[0].NotificationID != x.Recipients[0].NotificationID {
		t.Fatal("duplicate", y)
	}
	if len(calls["00000000-0000-4000-8000-000000000001"]) != 1 {
		t.Fatal("early retry")
	}
	exec("UPDATE safety_alert_recipients SET attempted_at=NOW()-INTERVAL '31 seconds' WHERE alert_id=$1", x.ID)
	fail = false
	y = post(body, 200)
	keys := calls["00000000-0000-4000-8000-000000000001"]
	if len(keys) != 2 || keys[0] != keys[1] || y.Status != "accepted" {
		t.Fatal("retry not idempotent", y, keys)
	}
	call(0, "POST", "/api/chat/safety-alerts", `{"clientId":"help","kind":"safe"}`, 409)
	exec("DELETE FROM trusted_contacts WHERE owner_id=$1 AND contact_id=$2", ids[0], ids[2])
	call(2, "GET", path, "", 404)
	y = post(body, 207)
	if y.Recipients[1].InApp || y.Recipients[1].PushStatus != "revoked" {
		t.Fatal(y)
	}
	// Revocation between reservation and transport must not send.
	exec("UPDATE safety_alert_recipients SET push_status='pending' WHERE alert_id=$1 AND user_id=$2", x.ID, ids[2])
	before := len(calls["00000000-0000-4000-8000-000000000002"])
	s.dispatchSafetyAlert(ctx, x.ID, "help", ids[2])
	if len(calls["00000000-0000-4000-8000-000000000002"]) != before {
		t.Fatal("revoked recipient sent")
	}
	exec("DELETE FROM push_subscriptions WHERE user_id=$1", ids[1])
	y = post(`{"clientId":"no-sub","kind":"help"}`, 207)
	if len(y.Recipients) != 1 || y.Recipients[0].PushStatus != "no_subscription" {
		t.Fatal(y)
	}
}
