package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestQRLoginIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	// QR rate limits use time-bucketed keys. Reserve only unused subjects
	// and clean all buckets for them, including a bucket boundary during a run.
	rateKeys := func(c context.Context, patterns []string) ([]string, error) {
		var keys []string
		for _, pattern := range patterns {
			it := rdb.Scan(c, 0, pattern, 100).Iterator()
			for it.Next(c) {
				keys = append(keys, it.Val())
			}
			if err := it.Err(); err != nil {
				return nil, err
			}
		}
		return keys, nil
	}
	ownRateKeys := func(patterns []string) {
		t.Helper()
		if keys, err := rateKeys(ctx, patterns); err != nil || len(keys) != 0 {
			t.Fatal("QR rate fixture subject not free", err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			keys, err := rateKeys(cleanup, patterns)
			if err != nil {
				t.Error(err)
				return
			}
			if len(keys) > 0 {
				if err = rdb.Del(cleanup, keys...).Err(); err != nil {
					t.Error(err)
					return
				}
			}
			if remaining, err := rateKeys(cleanup, patterns); err != nil || len(remaining) != 0 {
				t.Error("QR rate fixture cleanup incomplete", err)
			}
		})
	}
	reserveIP := func(prefix string, port int) string {
		t.Helper()
		offset := int(time.Now().UnixNano() % 200)
		for i := 0; i < 200; i++ {
			host := fmt.Sprintf("%s.%d", prefix, (offset+i)%200+1)
			patterns := []string{"chatnet:rate:qr-start-ip:*:" + host, "chatnet:rate:qr-poll-ip:*:" + host}
			keys, err := rateKeys(ctx, patterns)
			if err != nil {
				t.Fatal(err)
			}
			if len(keys) != 0 {
				continue
			}
			ownRateKeys(patterns)
			return fmt.Sprintf("%s:%d", host, port)
		}
		t.Fatal("no unused QR fixture address")
		return ""
	}
	const secret = "qr-login-fixture"
	var ids [3]int64
	var tokens, sids, refreshes [3]string
	var sessionKeys []string
	rememberSession := func(userID int64, sid string) {
		for _, state := range []string{"active", "revoked"} {
			sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:auth:session:%s:%d:%s", state, userID, sid))
		}
	}
	t.Cleanup(func() {
		cleanupCtx, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		if len(sessionKeys) > 0 {
			if err := rdb.Del(cleanupCtx, sessionKeys...).Err(); err != nil {
				t.Error("clean QR fixture session keys failed")
			}
		}
	})
	for i := range ids {
		name := fmt.Sprintf("qr_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		ownRateKeys([]string{fmt.Sprintf("chatnet:rate:qr-scan-user:*:%d", ids[i]), fmt.Sprintf("chatnet:rate:qr-decision-user:*:%d", ids[i])})
		refreshes[i], e = randomURL(32)
		if e != nil {
			t.Fatal(e)
		}
		if e = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,user_agent) VALUES($1,$2,NOW()+INTERVAL '1 hour','phone fixture') RETURNING session_id::text", sessionHash(refreshes[i]), ids[i]).Scan(&sids[i]); e != nil {
			t.Fatal(e)
		}
		rememberSession(ids[i], sids[i])
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sids[i])
		if e != nil {
			t.Fatal(e)
		}
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerQRLogin(mux)
	mux.HandleFunc("POST /api/auth/sessions/list", s.listSessions)
	mux.HandleFunc("POST /api/auth/sessions/revoke", s.revokeSession)
	const base = "/api/auth/qr"
	ip := reserveIP("203.0.113", 45678)
	req := func(token, method, path, body, remote string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = remote
		r.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0) Chrome/123.0 Safari/537.36")
		r.Header.Set("X-Forwarded-For", "198.51.100.200") // not a trusted proxy
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(token, method, path, body string, status int) []byte {
		t.Helper()
		w := req(token, method, path, body, ip)
		if w.Code != status {
			t.Fatalf("%s %s: got%d want%d", method, path, w.Code, status)
		}
		if strings.HasPrefix(path, base) && w.Code != 401 && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("cacheable QR response")
		}
		return w.Body.Bytes()
	}
	type qr struct {
		QRCode, WebSecret string
		ExpiresAt         time.Time
		ExpiresInSeconds  int
	}
	start := func() qr {
		t.Helper()
		var v qr
		if e := json.Unmarshal(call("", "POST", base+"/start", "", 201), &v); e != nil || !validQRToken(v.QRCode) || !validQRToken(v.WebSecret) || v.QRCode == v.WebSecret || v.ExpiresInSeconds != 120 {
			t.Fatal("invalid QR start", e)
		}
		t.Cleanup(func() {
			cleanupCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
			defer cancel()
			if err := rdb.Del(cleanupCtx, qrKey(v.QRCode)).Err(); err != nil {
				t.Errorf("clean fixture QR: %v", err)
			}
		})
		ttl, e := rdb.PTTL(ctx, qrKey(v.QRCode)).Result()
		if e != nil || ttl <= 110*time.Second || ttl > qrLoginTTL {
			t.Fatal("bad QR TTL", ttl, e)
		}
		raw, e := rdb.HGetAll(ctx, qrKey(v.QRCode)).Result()
		if e != nil {
			t.Fatal(e)
		}
		for _, value := range raw {
			if value == v.WebSecret || value == v.QRCode {
				t.Fatal("raw credential in Redis")
			}
		}
		return v
	}
	scan := func(q qr) string { return fmt.Sprintf(`{"qrCode":%q}`, q.QRCode) }
	decision := func(q qr, allow bool) string { return fmt.Sprintf(`{"qrCode":%q,"allow":%t}`, q.QRCode, allow) }
	poll := func(q qr) string { return fmt.Sprintf(`{"qrCode":%q,"webSecret":%q}`, q.QRCode, q.WebSecret) }
	noToken := func(raw []byte, status string) {
		t.Helper()
		var m map[string]any
		if e := json.Unmarshal(raw, &m); e != nil || m["status"] != status || m["token"] != nil || m["refreshToken"] != nil {
			t.Fatal("unexpected status/session", status, e)
		}
	}
	q := start()
	noToken(call("", "POST", base+"/poll", poll(q), 200), "pending")
	call("", "POST", base+"/poll", scan(q), 400)
	wrong := q
	wrong.WebSecret, e = randomURL(32)
	if e != nil {
		t.Fatal(e)
	}
	call("", "POST", base+"/poll", poll(wrong), 404)
	call("", "POST", base+"/scan", scan(q), 401)
	call(tokens[0], "POST", base+"/decision", decision(q, true), 409)
	raw := call(tokens[0], "POST", base+"/scan", scan(q), 200)
	var metadata qrDevice
	if e = json.Unmarshal(raw, &metadata); e != nil || metadata.Browser != "Chrome" || metadata.OS != "Windows" || metadata.NetworkHint != "203.0.113.0/24" || metadata.Region != nil || strings.Contains(string(raw), q.WebSecret) {
		t.Fatal("metadata invalid", e)
	}
	noToken(call("", "POST", base+"/poll", poll(q), 200), "scanned")
	call(tokens[1], "POST", base+"/scan", scan(q), 409)
	call(tokens[1], "POST", base+"/decision", decision(q, true), 409)
	noToken(call(tokens[0], "POST", base+"/decision", decision(q, true), 200), "approved")
	call("", "POST", base+"/poll", poll(wrong), 404)
	// Concurrent authorized polls: exactly one can create a session.
	type outcome struct{ w *httptest.ResponseRecorder }
	results := make(chan outcome, 5)
	var wg sync.WaitGroup
	for i := 0; i < 5; i++ {
		wg.Add(1)
		go func() { defer wg.Done(); results <- outcome{req("", "POST", base+"/poll", poll(q), ip)} }()
	}
	wg.Wait()
	close(results)
	var granted struct {
		Status, Token, RefreshToken string
		User                        user
	}
	success := 0
	for v := range results {
		if v.w.Code == 200 {
			success++
			if e = json.Unmarshal(v.w.Body.Bytes(), &granted); e != nil {
				t.Fatal(e)
			}
		} else if v.w.Code != 409 {
			t.Fatal("unexpected poll status", v.w.Code)
		}
	}
	if success != 1 || granted.Status != "approved" || granted.User.ID != ids[0] || granted.Token == "" || granted.RefreshToken == "" {
		t.Fatal("QR claim not one-time", success)
	}
	claims, e := authx.Parse(secret, granted.Token)
	if e != nil || claims.UserID != ids[0] || claims.SessionID == "" || claims.SessionID == sids[0] {
		t.Fatal("web session missing", e)
	}
	rememberSession(ids[0], claims.SessionID)
	active, e := authx.SessionActive(ctx, db, claims)
	if e != nil || !active {
		t.Fatal("web session inactive", e)
	}
	var sessions []managedSession
	if e = json.Unmarshal(call("", "POST", "/api/auth/sessions/list", fmt.Sprintf(`{"refreshToken":%q}`, refreshes[0]), 200), &sessions); e != nil {
		t.Fatal(e)
	}
	found := false
	for _, ss := range sessions {
		if ss.ID == claims.SessionID {
			found = true
			if !strings.Contains(ss.UserAgent, "Chrome") {
				t.Fatal("wrong device metadata")
			}
		}
	}
	if !found {
		t.Fatal("web session not listed")
	}
	call("", "POST", "/api/auth/sessions/revoke", fmt.Sprintf(`{"refreshToken":%q,"sessionId":%q}`, refreshes[0], claims.SessionID), 204)
	active, e = authx.SessionActive(ctx, db, claims)
	if e != nil || active {
		t.Fatal("web session not revoked", e)
	}
	if ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[0], claims.SessionID)).Result(); err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
		t.Fatal("web revocation marker must outlive access token", err)
	}
	// Two phones scan, only one is bound; denial never issues credentials.
	q = start()
	scanResults := make(chan struct{ actor, status int }, 2)
	for i := 0; i < 2; i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			scanResults <- struct{ actor, status int }{i, req(tokens[i], "POST", base+"/scan", scan(q), ip).Code}
		}(i)
	}
	wg.Wait()
	close(scanResults)
	winner := -1
	for v := range scanResults {
		if v.status == 200 {
			if winner != -1 {
				t.Fatal("two scanners accepted")
			}
			winner = v.actor
		} else if v.status != 409 {
			t.Fatal(v.status)
		}
	}
	if winner < 0 {
		t.Fatal("no scanner")
	}
	call(tokens[1-winner], "POST", base+"/decision", decision(q, true), 409)
	noToken(call(tokens[winner], "POST", base+"/decision", decision(q, false), 200), "denied")
	noToken(call("", "POST", base+"/poll", poll(q), 200), "denied")
	// Expire only a fixture QR; never flush Redis.
	q = start()
	if e = rdb.PExpire(ctx, qrKey(q.QRCode), time.Millisecond).Err(); e != nil {
		t.Fatal(e)
	}
	time.Sleep(10 * time.Millisecond)
	call(tokens[0], "POST", base+"/scan", scan(q), 404)
	call("", "POST", base+"/poll", poll(q), 404)
	q = start()
	call(tokens[1], "POST", base+"/scan", scan(q), 200)
	if _, e = db.Exec(ctx, "DELETE FROM auth_sessions WHERE session_id=$1::uuid", sids[1]); e != nil {
		t.Fatal(e)
	}
	call(tokens[1], "POST", base+"/decision", decision(q, true), 401)
	noToken(call("", "POST", base+"/poll", poll(q), 200), "scanned")
	// Revocation after approval but before browser claim also fails closed.
	q = start()
	call(tokens[2], "POST", base+"/scan", scan(q), 200)
	call(tokens[2], "POST", base+"/decision", decision(q, true), 200)
	if _, e = db.Exec(ctx, "DELETE FROM auth_sessions WHERE session_id=$1::uuid", sids[2]); e != nil {
		t.Fatal(e)
	}
	call("", "POST", base+"/poll", poll(q), 401)
	call("", "POST", base+"/poll", poll(q), 409)
	// The QR is a one-time authorization, not a retryable session credential.
	snapshot := func(excludePhone string) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
			'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY token_hash),'[]') FROM auth_sessions s WHERE user_id=$1 AND session_id::text<>$2),
			'events',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM account_security_events e WHERE user_id=$1))::text`, ids[0], excludePhone).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	approved := func() qr {
		t.Helper()
		q := start()
		call(tokens[0], "POST", base+"/scan", scan(q), 200)
		noToken(call(tokens[0], "POST", base+"/decision", decision(q, true), 200), "approved")
		return q
	}
	assertBurned := func(q qr) {
		t.Helper()
		fields, err := rdb.HGetAll(ctx, qrKey(q.QRCode)).Result()
		if err != nil || fields["state"] != "consumed" || fields["user"] != "" || fields["sid"] != "" || fields["agent"] != "" {
			t.Fatal("consumed QR retained approving credentials or changed state")
		}
		noGrace, err := rdb.PTTL(ctx, qrKey(q.QRCode)).Result()
		if err != nil || noGrace <= 0 || noGrace > qrLoginTTL {
			t.Fatal("consumed QR TTL invalid")
		}
		call("", "POST", base+"/poll", poll(q), 409)
	}
	var webClaims *authx.Claims
	if !t.Run("commit fault consumes authorization without session", func(t *testing.T) {
		faultQR := approved()
		before := snapshot("")
		name := fmt.Sprintf("qr_session_commit_fixture_%d", ids[0])
		exec := func(sql string) {
			t.Helper()
			if _, err := db.Exec(ctx, sql); err != nil {
				t.Fatal(err)
			}
		}
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture QR commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		func() {
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON auth_sessions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", name, ids[0], name))
			defer exec("DROP TRIGGER " + name + " ON auth_sessions")
			raw := call("", "POST", base+"/poll", poll(faultQR), 503)
			var failed map[string]any
			if err := json.Unmarshal(raw, &failed); err != nil || failed["token"] != nil || failed["refreshToken"] != nil {
				t.Fatal("failed QR poll exposed session credentials")
			}
			if snapshot("") != before {
				t.Fatal("failed QR commit changed session or security history")
			}
			assertBurned(faultQR)
		}()
		counts := func() (int, int) {
			t.Helper()
			var sessions, events int
			if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM auth_sessions WHERE user_id=$1),
				(SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='qr_login')`, ids[0]).Scan(&sessions, &events); err != nil {
				t.Fatal(err)
			}
			return sessions, events
		}
		priorSessions, priorEvents := counts()
		freshQR := approved()
		var v struct {
			Status, Token, RefreshToken string
			User                        user
		}
		if err := json.Unmarshal(call("", "POST", base+"/poll", poll(freshQR), 200), &v); err != nil || v.Status != "approved" ||
			v.User.ID != ids[0] || v.Token == "" || v.RefreshToken == "" {
			t.Fatal("fresh QR after failed commit did not grant a session")
		}
		claims, err := authx.Parse(secret, v.Token)
		if err != nil || claims.UserID != ids[0] || claims.SessionID == "" || claims.SessionID == sids[0] {
			t.Fatal("fresh QR did not create separate web session")
		}
		rememberSession(ids[0], claims.SessionID)
		webClaims = claims
		active, err := authx.SessionActive(ctx, db, webClaims)
		if err != nil || !active {
			t.Fatal("fresh QR session inactive")
		}
		assertBurned(freshQR)
		if sessions, events := counts(); sessions != priorSessions+1 || events != priorEvents+1 {
			t.Fatal("fresh QR did not create exactly one session and security event")
		}
	}) {
		return
	}
	if !t.Run("approval revoked during browser claim", func(t *testing.T) {
		inFlight := approved()
		before := snapshot(sids[0])
		writer, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer writer.Rollback(ctx)
		var holder int
		if err = writer.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
			t.Fatal(err)
		}
		if _, err = writer.Exec(ctx, "SELECT id FROM users WHERE id=$1 FOR UPDATE", ids[0]); err != nil {
			t.Fatal(err)
		}
		result := make(chan *httptest.ResponseRecorder, 1)
		go func() { result <- req("", "POST", base+"/poll", poll(inFlight), ip) }()
		wait, stop := context.WithTimeout(ctx, 5*time.Second)
		defer stop()
		for {
			var blocked bool
			state, err := rdb.HGet(wait, qrKey(inFlight.QRCode), "state").Result()
			if err != nil {
				t.Fatal(err)
			}
			if err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity a WHERE $1::int=ANY(pg_blocking_pids(a.pid))
				AND a.query LIKE '%FROM users WHERE id=$1 FOR UPDATE%')`, holder).Scan(&blocked); err != nil {
				t.Fatal(err)
			}
			if state == "consumed" && blocked {
				break
			}
			select {
			case <-wait.Done():
				t.Fatal("browser claim did not consume QR and wait for user lock")
			case <-time.After(10 * time.Millisecond):
			}
		}
		if tag, err := writer.Exec(wait, "DELETE FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid", ids[0], sids[0]); err != nil || tag.RowsAffected() != 1 {
			t.Fatal("could not revoke approving session", err)
		}
		if err = writer.Commit(wait); err != nil {
			t.Fatal(err)
		}
		select {
		case w := <-result:
			var failed map[string]any
			if w.Code != 401 || w.Header().Get("Cache-Control") != "no-store" || json.Unmarshal(w.Body.Bytes(), &failed) != nil ||
				failed["token"] != nil || failed["refreshToken"] != nil {
				t.Fatal("in-flight revoked approval granted session")
			}
		case <-wait.Done():
			t.Fatal("browser claim did not finish after revocation")
		}
		if snapshot(sids[0]) != before {
			t.Fatal("revoked approval changed unrelated sessions or security history")
		}
		assertBurned(inFlight)
		active, err := authx.SessionActive(ctx, db, webClaims)
		if err != nil || !active {
			t.Fatal("existing web session was affected")
		}
	}) {
		return
	}
	// Per-IP creation limit, distinct fixture address, no shared Redis flush.
	rateIP := reserveIP("198.51.100", 45679)
	for i := 0; i < 20; i++ {
		w := req("", "POST", base+"/start", "", rateIP)
		if w.Code != 201 {
			t.Fatal("premature rate limit", w.Code)
		}
		var v qr
		if e = json.Unmarshal(w.Body.Bytes(), &v); e != nil {
			t.Fatal(e)
		}
		if err := rdb.Del(ctx, qrKey(v.QRCode)).Err(); err != nil {
			t.Fatalf("clean rate-limit fixture QR: %v", err)
		}
	}
	if w := req("", "POST", base+"/start", "", rateIP); w.Code != 429 {
		t.Fatal("missing creation rate limit", w.Code)
	}
}
