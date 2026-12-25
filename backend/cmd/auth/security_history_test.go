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
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestSecurityHistoryIntegration(t *testing.T) {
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
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	// All account credentials, addresses and the mail endpoint are synthetic.
	password := "fixture-security-password"
	hash, e := bcrypt.GenerateFromPassword([]byte(password), bcrypt.MinCost)
	if e != nil {
		t.Fatal(e)
	}
	var users [3]int64
	var names [3]string
	for i := range users {
		names[i] = fmt.Sprintf("security_history_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,$2) RETURNING id", names[i]+"@example.invalid", names[i], string(hash)).Scan(&users[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
	}
	var emails atomic.Int64
	received := make(chan string, 10)
	fake := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.URL.Path != "/emails" {
			t.Error("unexpected fake mail request")
		}
		b, _ := io.ReadAll(r.Body)
		emails.Add(1)
		received <- string(b)
		w.WriteHeader(500)
	}))
	defer fake.Close()
	const secret = "security-history-fixture"
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: secret, emailFrom: "fixture@example.invalid", resendKey: "fixture", resendBase: fake.URL}
	mux := s.routes()
	chrome := "Mozilla/5.0 (Windows NT 10.0) Chrome/120.0"
	firefox := "Mozilla/5.0 (Android) Firefox/120.0"
	do := func(method, path, body, token, ua, ip string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = ip
		r.Header.Set("User-Agent", ua)
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	type session struct{ Token, RefreshToken string }
	login := func(idx int, ua, ip, pw string, status int) session {
		t.Helper()
		raw := do("POST", "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":%q}`, names[idx]+"@example.invalid", pw), "", ua, ip, status)
		var v session
		if status == 200 && (json.Unmarshal(raw, &v) != nil || v.Token == "" || v.RefreshToken == "") {
			t.Fatal("bad session response")
		}
		return v
	}
	first := login(0, chrome, "192.0.2.10:1000", password, 200)
	second := login(0, chrome, "192.0.2.11:1001", password, 200)
	if emails.Load() != 0 {
		t.Fatal("first or known device alerted")
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(users[0]))
	defer sub.Close()
	if _, e = sub.Receive(ctx); e != nil {
		t.Fatal(e)
	}
	third := login(0, firefox, "198.51.100.77:1002", password, 200)
	msg, e := sub.ReceiveMessage(ctx)
	if e != nil || !strings.Contains(msg.Payload, "security.login") {
		t.Fatal("missing realtime alert", e)
	}
	select {
	case mail := <-received:
		if !strings.Contains(mail, names[0]+"@example.invalid") || !strings.Contains(mail, "New sign-in") || strings.Contains(mail, "198.51.100.77") || strings.Contains(mail, third.RefreshToken) {
			t.Fatal("invalid security email")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("missing attempted alert email")
	}
	known := login(0, firefox, "198.51.100.99:1003", password, 200)
	for i := 0; i < 5; i++ {
		login(0, firefox, "198.51.100.77:1004", "incorrect-fixture", 401)
	}
	var warned, attempts, failRows int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND new_device", users[0]).Scan(&warned); e != nil || warned != 1 {
		t.Fatal(warned, e)
	}
	if e = db.QueryRow(ctx, "SELECT COALESCE(sum(attempts),0),count(*) FROM account_security_events WHERE user_id=$1 AND kind='login_failed'", users[0]).Scan(&attempts, &failRows); e != nil || attempts != 5 || failRows > 2 {
		t.Fatal(attempts, failRows, e)
	}
	if emails.Load() != 1 {
		t.Fatal("known device sent another email")
	}
	// Both kinds of session revocation log only the actor's account.
	var firstID string
	if e = db.QueryRow(ctx, "SELECT session_id::text FROM auth_sessions WHERE token_hash=$1", sessionHash(first.RefreshToken)).Scan(&firstID); e != nil {
		t.Fatal(e)
	}
	do("POST", "/api/auth/sessions/revoke", fmt.Sprintf(`{"refreshToken":%q,"sessionId":%q}`, known.RefreshToken, firstID), "", firefox, "198.51.100.99:1003", 204)
	do("POST", "/api/auth/sessions/revoke-others", fmt.Sprintf(`{"refreshToken":%q}`, known.RefreshToken), "", firefox, "198.51.100.99:1003", 204)
	var revokeCount int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='other_session_revoked'", users[0]).Scan(&revokeCount); e != nil || revokeCount != 2 {
		t.Fatal(revokeCount, e)
	}
	do("PUT", "/api/auth/password", fmt.Sprintf(`{"currentPassword":%q,"newPassword":"fixture-changed-password"}`, password), known.Token, firefox, "198.51.100.99:1003", 200)
	var changed int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='password_changed'", users[0]).Scan(&changed); e != nil || changed != 1 {
		t.Fatal(changed, e)
	}
	other := login(1, chrome, "203.0.113.23:1005", password, 200)
	const path = "/api/auth/security/history"
	type history struct {
		Events     []securityEvent
		NextBefore *int64
	}
	list := func(token, q string) history {
		t.Helper()
		raw := do("GET", path+q, "", token, chrome, "192.0.2.10:1000", 200)
		if strings.Contains(string(raw), names[0]) || strings.Contains(string(raw), "198.51.100.77") || strings.Contains(string(raw), second.RefreshToken) {
			t.Fatal("private login history data leaked")
		}
		var v history
		if e = json.Unmarshal(raw, &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	own := list(known.Token, "?limit=2")
	if len(own.Events) != 2 || own.NextBefore == nil || own.Events[0].Kind != "password_changed" {
		t.Fatal(own)
	}
	next := list(known.Token, fmt.Sprintf("?before=%d&limit=2", *own.NextBefore))
	if len(next.Events) != 2 || next.Events[0].ID >= own.Events[1].ID {
		t.Fatal(next)
	}
	all := list(known.Token, "")
	hasMasked := false
	for _, v := range all.Events {
		if v.NetworkHint == "198.51.100.0/24" && v.Browser == "Firefox" && v.DeviceType == "Android" {
			hasMasked = true
		}
	}
	if !hasMasked {
		t.Fatal("masked device data absent")
	}
	otherHistory := list(other.Token, "?userId="+fmt.Sprint(users[0]))
	if len(otherHistory.Events) != 1 || otherHistory.Events[0].NetworkHint != "203.0.113.0/24" {
		t.Fatal(otherHistory)
	}
	// A dormant account with no active session is not a new account, even if
	// retention has already purged all evidence of its previous login.
	if _, e = db.Exec(ctx, "UPDATE users SET created_at=NOW()-INTERVAL '96 days' WHERE id=$1", users[2]); e != nil {
		t.Fatal(e)
	}
	if _, e = db.Exec(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,created_at)
 VALUES($1,'login','Chrome','Windows','192.0.2.0/24',NOW()-INTERVAL '95 days')`, users[2]); e != nil {
		t.Fatal(e)
	}
	if e = s.expireSecurityHistory(ctx); e != nil {
		t.Fatal(e)
	}
	var remaining int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1", users[2]).Scan(&remaining); e != nil || remaining != 0 {
		t.Fatal("dormant history was not purged", remaining, e)
	}
	dormant := login(2, firefox, "203.0.113.44:1006", password, 200)
	dormantHistory := list(dormant.Token, "")
	if len(dormantHistory.Events) != 1 || !dormantHistory.Events[0].NewDevice {
		t.Fatal("dormant account new device not alerted", dormantHistory)
	}
	timer := time.NewTimer(5 * time.Second)
	defer timer.Stop()
dormantAlert:
	for {
		select {
		case mail := <-received:
			if strings.Contains(mail, names[2]+"@example.invalid") && strings.Contains(mail, "New sign-in") {
				break dormantAlert
			}
		case <-timer.C:
			t.Fatal("missing dormant account email")
		}
	}
	// Retention applies even between cleanup runs, and the FK cascades on deletion.
	var old int64
	if e = db.QueryRow(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,created_at)
 VALUES($1,'login','Chrome','Windows','',NOW()-INTERVAL '91 days') RETURNING id`, users[0]).Scan(&old); e != nil {
		t.Fatal(e)
	}
	for _, v := range list(known.Token, "").Events {
		if v.ID == old {
			t.Fatal("expired event exposed")
		}
	}
	if e = s.expireSecurityHistory(ctx); e != nil {
		t.Fatal(e)
	}
	var count int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE id=$1", old).Scan(&count); e != nil || count != 0 {
		t.Fatal(count, e)
	}
	if _, e = db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[0]); e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1", users[0]).Scan(&count); e != nil || count != 0 {
		t.Fatal(count, e)
	}
}
