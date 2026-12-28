package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

func TestSafetyAlertCommitRecoveryIntegration(t *testing.T) {
	f := newInviteIntegrationFixture(t)
	const secret = "synthetic-safety-recovery"
	exec := func(t *testing.T, query string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(f.ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, query string, args ...any) {
		t.Cleanup(func() {
			ctx, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := f.db.Exec(ctx, query, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var tokens [5]string
	for i, user := range f.users {
		var name string
		if err := f.db.QueryRow(f.ctx, "SELECT username FROM users WHERE id=$1", user).Scan(&name); err != nil {
			t.Fatal(err)
		}
		sid := uuid.NewString()
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", "safety-recovery-fixture-"+sid, user, sid)
		token, err := authx.Sign(secret, user, name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
		tokens[i] = token
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", user, sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", user, sid)
		if n, e := f.rdb.Exists(f.ctx, active, revoked).Result(); e != nil || n != 0 {
			t.Fatal("fixture session cache occupied", e)
		}
		t.Cleanup(func() {
			ctx, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if e := f.rdb.Del(ctx, active, revoked).Err(); e != nil {
				t.Error(e)
			}
		})
	}
	var subs [4]string
	for i := 1; i <= 3; i++ {
		exec(t, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", f.users[0], f.users[i])
		if i == 3 {
			exec(t, "INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),true,true)", f.users[0], f.users[i])
		} else {
			exec(t, "INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location,status,receive_safety,receive_location,accepted_at) VALUES($1,$2,LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),true,true,'accepted',true,$3,NOW())", f.users[0], f.users[i], i == 2)
		}
		subs[i] = uuid.NewString()
		exec(t, "INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1,$2)", subs[i], f.users[i])
	}
	type pushCall struct {
		Key  string   `json:"idempotency_key"`
		IDs  []string `json:"include_subscription_ids"`
		Data struct {
			Type         string `json:"type"`
			Source       string `json:"notificationSource"`
			Alert        int64  `json:"safetyAlertId"`
			Notification int64  `json:"notificationId"`
		} `json:"data"`
	}
	var mu sync.Mutex
	var calls []pushCall
	old := http.DefaultTransport
	http.DefaultTransport = safetyMockTransport(func(r *http.Request) (*http.Response, error) {
		// Intercept all HTTP, never fall through to a network transport.
		if r.Method != "POST" || r.URL.Host != "api.onesignal.com" || r.URL.Path != "/notifications" {
			t.Error("unexpected fixture transport target")
			return nil, fmt.Errorf("unexpected fixture transport target")
		}
		raw, err := io.ReadAll(io.LimitReader(r.Body, 64*1024))
		if err != nil {
			return nil, err
		}
		var p pushCall
		if json.Unmarshal(raw, &p) != nil || p.Key == "" || len(p.IDs) != 1 || p.Data.Type != "safety.alert" || p.Data.Source != "safety" || p.Data.Alert <= 0 || p.Data.Notification <= 0 || strings.Contains(string(raw), "latitude") || strings.Contains(string(raw), "longitude") || strings.Contains(string(raw), "12.3456") || strings.Contains(string(raw), "45.6789") {
			t.Error("invalid mock alert payload or coordinate exposure")
			return nil, fmt.Errorf("invalid fixture push")
		}
		mu.Lock()
		calls = append(calls, p)
		mu.Unlock()
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"id":"fixture-accepted"}`)), Header: make(http.Header)}, nil
	})
	defer func() { http.DefaultTransport = old }()
	s := &server{db: f.db, redis: f.rdb, jwtSecret: secret, push: onesignalx.New("fixture-app", "fixture-key")}
	mux := http.NewServeMux()
	s.registerSafetyAlerts(mux)
	s.registerTrustedContacts(mux)
	call := func(t *testing.T, actor int, method, path, body string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(f.ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("actor=%d method=%s HTTP%d want%d", actor, method, w.Code, want)
		}
		return w.Body.Bytes()
	}
	var channels [5]<-chan *redis.Message
	for i, user := range f.users {
		sub := f.rdb.Subscribe(f.ctx, userChannel(user))
		defer sub.Close()
		if _, err := sub.Receive(f.ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	checkEvents := func(t *testing.T, want map[int]string) {
		t.Helper()
		for i, ch := range channels {
			marker := fmt.Sprintf("safety-commit-fixture-%d-%d-%d", f.users[0], i, time.Now().UnixNano())
			ctx, stop := context.WithTimeout(f.ctx, 3*time.Second)
			if n, e := f.rdb.Publish(ctx, userChannel(f.users[i]), marker).Result(); e != nil || n < 1 {
				stop()
				t.Fatal("fixture marker failed", e)
			}
			count := 0
		read:
			for {
				select {
				case m, ok := <-ch:
					if !ok || m == nil {
						stop()
						t.Fatal("fixture subscription closed")
					}
					if m.Payload == marker {
						break read
					}
					var event realtimeEvent
					if json.Unmarshal([]byte(m.Payload), &event) != nil || event.Type != want[i] || event.ConversationID != 0 {
						stop()
						t.Fatalf("unexpected alert/contact event for actor%d", i)
					}
					count++
				case <-ctx.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			n := 0
			if want[i] != "" {
				n = 1
			}
			if count != n {
				t.Fatalf("actor%d event count=%d want=%d", i, count, n)
			}
		}
	}
	checkPush := func(t *testing.T, want int) []pushCall {
		t.Helper()
		mu.Lock()
		defer mu.Unlock()
		if len(calls) != want {
			t.Fatalf("mock push count=%d want=%d", len(calls), want)
		}
		return append([]pushCall(nil), calls...)
	}
	const clientID = "safety-commit-recovery"
	const body = `{"clientId":"safety-commit-recovery","kind":"help","shareLocation":true,"latitude":12.3456,"longitude":45.6789}`
	api := "/api/chat/safety-alerts"
	checkEmpty := func(t *testing.T) {
		t.Helper()
		f.count(t, 0, "SELECT count(*) FROM safety_alerts WHERE sender_id=$1", f.users[0])
		f.count(t, 0, "SELECT count(*) FROM safety_alert_recipients WHERE user_id=ANY($1::bigint[])", f.users[:])
		checkPush(t, 0)
		checkEvents(t, nil)
	}
	t.Run("deferred recipient commit fault", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("safety_recovery_%d", f.users[0])}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture safety commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON safety_alert_recipients DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", ident, f.users[2], ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON safety_alert_recipients")
		call(t, 0, http.MethodPost, api, body, 503)
		checkEmpty(t)
	})
	if t.Failed() {
		return
	}
	// Consent changes after the failed commit, before a fresh retry.
	call(t, 0, http.MethodDelete, fmt.Sprintf("/api/users/%d/trusted-contact", f.users[1]), "", 204)
	checkEvents(t, map[int]string{0: "trusted-contact.updated", 1: "trusted-contact.updated"})
	checkPush(t, 0)
	var accepted safetyAlertResult
	if e := json.Unmarshal(call(t, 0, http.MethodPost, api, body, 201), &accepted); e != nil || accepted.ID <= 0 || accepted.Kind != "help" || accepted.Status != "accepted" || len(accepted.Recipients) != 1 || accepted.Recipients[0].UserID != f.users[2] || !accepted.Recipients[0].InApp || !accepted.Recipients[0].LocationShared || accepted.Recipients[0].PushStatus != "accepted" {
		t.Fatal("retry recipient projection incorrect", e)
	}
	rec := accepted.Recipients[0]
	f.count(t, 1, "SELECT count(*) FROM safety_alerts WHERE id=$1 AND sender_id=$2 AND client_id=$3 AND kind='help' AND latitude=12.3456 AND longitude=45.6789", accepted.ID, f.users[0], clientID)
	f.count(t, 1, "SELECT count(*) FROM safety_alert_recipients WHERE alert_id=$1", accepted.ID)
	f.count(t, 1, "SELECT count(*) FROM safety_alert_recipients WHERE alert_id=$1 AND user_id=$2 AND id=$3 AND location_granted AND push_status='accepted'", accepted.ID, f.users[2], rec.NotificationID)
	var key string
	if err := f.db.QueryRow(f.ctx, "SELECT push_key::text FROM safety_alert_recipients WHERE id=$1", rec.NotificationID).Scan(&key); err != nil {
		t.Fatal(err)
	}
	p := checkPush(t, 1)[0]
	if p.IDs[0] != subs[2] || p.Key != key || p.Data.Alert != accepted.ID || p.Data.Notification != rec.NotificationID {
		t.Fatal("mock push not bound to committed recipient")
	}
	checkEvents(t, map[int]string{2: "feed.notification.updated"})
	path := fmt.Sprintf("%s/%d", api, accepted.ID)
	var visible struct {
		Coordinates locationPoint `json:"coordinates"`
	}
	if e := json.Unmarshal(call(t, 2, http.MethodGet, path, "", 200), &visible); e != nil || !visible.Coordinates.valid() || *visible.Coordinates.Latitude != 12.3456 || *visible.Coordinates.Longitude != 45.6789 {
		t.Fatal("authorized alert coordinates incorrect", e)
	}
	for _, actor := range []int{1, 3, 4} {
		call(t, actor, http.MethodGet, path, "", 404)
	}
	var version int64
	if err := f.db.QueryRow(f.ctx, "SELECT version FROM trusted_contacts WHERE owner_id=$1 AND contact_id=$2", f.users[0], f.users[3]).Scan(&version); err != nil {
		t.Fatal(err)
	}
	call(t, 3, http.MethodPost, fmt.Sprintf("/api/users/%d/trusted-contact/accept", f.users[0]), fmt.Sprintf(`{"version":%d,"receiveSafety":true,"receiveEmergencyLocation":true}`, version), 200)
	checkEvents(t, map[int]string{0: "trusted-contact.updated", 3: "trusted-contact.updated"})
	var replay safetyAlertResult
	if e := json.Unmarshal(call(t, 0, http.MethodPost, api, body, 200), &replay); e != nil || replay.ID != accepted.ID || len(replay.Recipients) != 1 || replay.Recipients[0] != rec {
		t.Fatal("replay expanded recipient set", e)
	}
	call(t, 3, http.MethodGet, path, "", 404)
	call(t, 0, http.MethodPost, api, `{"clientId":"safety-commit-recovery","kind":"safe"}`, 409)
	checkPush(t, 1)
	checkEvents(t, nil)
	call(t, 0, http.MethodDelete, fmt.Sprintf("/api/users/%d/trusted-contact", f.users[2]), "", 204)
	checkEvents(t, map[int]string{0: "trusted-contact.updated", 2: "trusted-contact.updated"})
	call(t, 2, http.MethodGet, path, "", 404)
	if e := json.Unmarshal(call(t, 0, http.MethodPost, api, body, 409), &replay); e != nil || replay.ID != accepted.ID || replay.Status != "no_recipients" || len(replay.Recipients) != 1 || replay.Recipients[0].InApp || replay.Recipients[0].LocationShared || replay.Recipients[0].PushStatus != "revoked" {
		t.Fatal("revoked alert remains accessible", e)
	}
	f.count(t, 1, "SELECT count(*) FROM safety_alerts WHERE sender_id=$1", f.users[0])
	f.count(t, 1, "SELECT count(*) FROM safety_alert_recipients WHERE alert_id=$1", accepted.ID)
	f.count(t, 0, "SELECT count(*) FROM visible_safety_alert_recipients WHERE alert_id=$1", accepted.ID)
	checkPush(t, 1)
	checkEvents(t, nil)
}
