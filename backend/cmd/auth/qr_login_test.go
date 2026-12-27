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
	const secret = "qr-login-fixture"
	var ids [3]int64
	var tokens, sids, refreshes [3]string
	for i := range ids {
		name := fmt.Sprintf("qr_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		refreshes[i], e = randomURL(32)
		if e != nil {
			t.Fatal(e)
		}
		if e = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,user_agent) VALUES($1,$2,NOW()+INTERVAL '1 hour','phone fixture') RETURNING session_id::text", sessionHash(refreshes[i]), ids[i]).Scan(&sids[i]); e != nil {
			t.Fatal(e)
		}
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
	ip := fmt.Sprintf("203.0.113.%d:45678", time.Now().UnixNano()%200+1)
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
	if e != nil || claims.SessionID == sids[0] {
		t.Fatal("web session missing", e)
	}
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
	// Per-IP creation limit, distinct fixture address, no shared Redis flush.
	rateIP := fmt.Sprintf("198.51.100.%d:45679", time.Now().UnixNano()%200+1)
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
