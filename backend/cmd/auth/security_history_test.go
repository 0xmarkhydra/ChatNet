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
	var sessionKeys []string
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		if len(sessionKeys) > 0 {
			if err := rdb.Del(cleanup, sessionKeys...).Err(); err != nil {
				t.Error("clean owned auth fixture session keys failed")
			}
		}
	}()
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
	// Vary only host octets to preserve the exact /24 masking assertions.
	firstBucket := time.Now().Unix() / 600
	var hosts []string
	ipScopes := []string{"login-ip", "password-change-ip"}
	offset := int(time.Now().UnixNano() % 240)
	for attempt := 0; attempt < 240; attempt++ {
		host := 1 + (offset+attempt)%240
		candidate := []string{
			fmt.Sprintf("192.0.2.%d", host), fmt.Sprintf("192.0.2.%d", host+1),
			fmt.Sprintf("198.51.100.%d", host+2), fmt.Sprintf("198.51.100.%d", host+3),
			fmt.Sprintf("203.0.113.%d", host+4), fmt.Sprintf("203.0.113.%d", host+5),
		}
		var keys []string
		for _, ip := range candidate {
			for _, scope := range ipScopes {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, firstBucket, ip))
			}
		}
		n, err := rdb.Exists(ctx, keys...).Result()
		if err != nil {
			t.Fatal("check security fixture IP rate keys", err)
		}
		if n == 0 {
			hosts = candidate
			break
		}
	}
	if len(hosts) == 0 {
		t.Fatal("no unused security fixture IP rate keys")
	}
	accountKeys := func(bucket int64) []string {
		var keys []string
		for i, uid := range users {
			keys = append(keys, fmt.Sprintf("chatnet:rate:login-email:%d:%s@example.invalid", bucket, names[i]),
				fmt.Sprintf("chatnet:rate:password-change-account:%d:%d", bucket, uid))
		}
		return keys
	}
	if n, err := rdb.Exists(ctx, accountKeys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("security fixture account rate keys occupied", err)
	}
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		var keys []string
		for b := firstBucket; b <= time.Now().Unix()/600; b++ {
			keys = append(keys, accountKeys(b)...)
			for _, ip := range hosts {
				for _, scope := range ipScopes {
					keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, b, ip))
				}
			}
		}
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error("clean security fixture rate keys failed", err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("security fixture rate keys remain", err)
		}
	}()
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
		if status == 200 {
			if json.Unmarshal(raw, &v) != nil || v.Token == "" || v.RefreshToken == "" {
				t.Fatal("bad session response")
			}
			claims, err := authx.Parse(secret, v.Token)
			if err != nil || claims.UserID != users[idx] || claims.SessionID == "" {
				t.Fatal("invalid security history fixture session")
			}
			for _, state := range []string{"active", "revoked"} {
				sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:auth:session:%s:%d:%s", state, users[idx], claims.SessionID))
			}
		}
		return v
	}
	first := login(0, chrome, hosts[0]+":1000", password, 200)
	second := login(0, chrome, hosts[1]+":1001", password, 200)
	if emails.Load() != 0 {
		t.Fatal("first or known device alerted")
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(users[0]))
	defer sub.Close()
	if _, e = sub.Receive(ctx); e != nil {
		t.Fatal(e)
	}
	// A failed sign-in commit must not leave history, a session, or an alert.
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	snapshot := func(includeExpired bool) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
			'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY token_hash),'[]') FROM auth_sessions s WHERE user_id=ANY($1::bigint[])),
			'events',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM account_security_events e WHERE user_id=ANY($1::bigint[])
				AND ($2 OR created_at>NOW()-INTERVAL '90 days')))::text`, users[:], includeExpired).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	if !t.Run("unusual sign-in commit failure emits no alert", func(t *testing.T) {
		before := snapshot(true)
		name := fmt.Sprintf("security_login_commit_fixture_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture login commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON auth_sessions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", name, users[0], name))
		defer exec("DROP TRIGGER " + name + " ON auth_sessions")
		raw := do("POST", "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":%q}`, names[0]+"@example.invalid", password), "", firefox, hosts[2]+":1002", 503)
		var failed map[string]any
		if json.Unmarshal(raw, &failed) != nil || failed["token"] != nil || failed["refreshToken"] != nil ||
			snapshot(true) != before || emails.Load() != 0 {
			t.Fatal("failed sign-in changed durable state or exposed credentials")
		}
		const marker = "fixture-security-commit-marker"
		if err := rdb.Publish(ctx, authx.UserChannel(users[0]), marker).Err(); err != nil {
			t.Fatal(err)
		}
		wait, stop := context.WithTimeout(ctx, 5*time.Second)
		defer stop()
		message, err := sub.ReceiveMessage(wait)
		if err != nil || message.Payload != marker {
			t.Fatal("failed sign-in published a security alert")
		}
	}) {
		return
	}
	third := login(0, firefox, hosts[2]+":1002", password, 200)
	msg, e := sub.ReceiveMessage(ctx)
	if e != nil || !strings.Contains(msg.Payload, "security.login") {
		t.Fatal("missing realtime alert", e)
	}
	select {
	case mail := <-received:
		if !strings.Contains(mail, names[0]+"@example.invalid") || !strings.Contains(mail, "New sign-in") || strings.Contains(mail, hosts[2]) || strings.Contains(mail, third.RefreshToken) {
			t.Fatal("invalid security email")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("missing attempted alert email")
	}
	known := login(0, firefox, hosts[3]+":1003", password, 200)
	for i := 0; i < 5; i++ {
		login(0, firefox, hosts[2]+":1004", "incorrect-fixture", 401)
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
	do("POST", "/api/auth/sessions/revoke", fmt.Sprintf(`{"refreshToken":%q,"sessionId":%q}`, known.RefreshToken, firstID), "", firefox, hosts[3]+":1003", 204)
	do("POST", "/api/auth/sessions/revoke-others", fmt.Sprintf(`{"refreshToken":%q}`, known.RefreshToken), "", firefox, hosts[3]+":1003", 204)
	var revokeCount int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='other_session_revoked'", users[0]).Scan(&revokeCount); e != nil || revokeCount != 2 {
		t.Fatal(revokeCount, e)
	}
	do("PUT", "/api/auth/password", fmt.Sprintf(`{"currentPassword":%q,"newPassword":"fixture-changed-password"}`, password), known.Token, firefox, hosts[3]+":1003", 200)
	var changed int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='password_changed'", users[0]).Scan(&changed); e != nil || changed != 1 {
		t.Fatal(changed, e)
	}
	other := login(1, chrome, hosts[4]+":1005", password, 200)
	const path = "/api/auth/security/history"
	type history struct {
		Events     []securityEvent
		NextBefore *int64
	}
	list := func(token, q string) history {
		t.Helper()
		raw := do("GET", path+q, "", token, chrome, hosts[0]+":1000", 200)
		if strings.Contains(string(raw), names[0]) || strings.Contains(string(raw), hosts[2]) || strings.Contains(string(raw), second.RefreshToken) {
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
	dormant := login(2, firefox, hosts[5]+":1006", password, 200)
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
	// Exercise the exact retention boundary and another account in the same delete.
	var expiredOther, recentOther int64
	if e = db.QueryRow(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,created_at)
		VALUES($1,'login','Chrome','Windows','',NOW()-INTERVAL '90 days') RETURNING id`, users[1]).Scan(&expiredOther); e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, `INSERT INTO account_security_events(user_id,kind,browser,device_type,network_hint,created_at)
		VALUES($1,'login','Chrome','Windows','',NOW()-INTERVAL '90 days'+INTERVAL '1 hour') RETURNING id`, users[1]).Scan(&recentOther); e != nil {
		t.Fatal(e)
	}
	checkOther := func() {
		t.Helper()
		found := false
		for _, v := range list(other.Token, "").Events {
			if v.ID == expiredOther || v.ID == old {
				t.Fatal("expired or foreign event exposed")
			}
			if v.ID == recentOther {
				found = true
			}
		}
		if !found {
			t.Fatal("recent boundary event missing")
		}
	}
	expectedRecent := snapshot(false)
	if !t.Run("retention commit failure preserves all rows", func(t *testing.T) {
		before := snapshot(true)
		name := fmt.Sprintf("security_retention_commit_fixture_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture retention commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER DELETE ON account_security_events DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.id=%d) EXECUTE FUNCTION %s()", name, old, name))
		defer exec("DROP TRIGGER " + name + " ON account_security_events")
		if err := s.expireSecurityHistory(ctx); err == nil || snapshot(true) != before {
			t.Fatal("failed retention deletion changed durable rows or sessions")
		}
		checkOther()
		for _, event := range list(known.Token, "").Events {
			if event.ID == old {
				t.Fatal("failed retention cleanup exposed expired event")
			}
		}
	}) {
		return
	}
	if e = s.expireSecurityHistory(ctx); e != nil {
		t.Fatal(e)
	}
	if snapshot(true) != expectedRecent {
		t.Fatal("retention retry removed recent rows or changed sessions")
	}
	checkOther()
	var count int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE id=$1", old).Scan(&count); e != nil || count != 0 {
		t.Fatal(count, e)
	}
	for _, token := range []string{first.Token, second.Token, third.Token} {
		claims, err := authx.Parse(secret, token)
		if err != nil {
			t.Fatal("invalid revoked fixture session")
		}
		ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", claims.UserID, claims.SessionID)).Result()
		if err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
			t.Fatal("revocation marker must outlive access token", err)
		}
	}
	if _, e = db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[0]); e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1", users[0]).Scan(&count); e != nil || count != 0 {
		t.Fatal(count, e)
	}
}
