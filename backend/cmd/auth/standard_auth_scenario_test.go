package main

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/base32"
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
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestStandardAuthScenarioIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	var fixture struct {
		Version int
		Actors  []struct {
			Role     string
			Password bool
			Devices  []string
		}
		RecoveryCodes                       int
		ExpectedActiveSessionsBeforeRestart map[string]int
	}
	data, err := os.ReadFile("testdata/standard-auth-v1/scenario.json")
	if err != nil || json.Unmarshal(data, &fixture) != nil || fixture.Version != 1 || len(fixture.Actors) != 3 || fixture.RecoveryCodes != 10 {
		t.Fatal("invalid standard auth manifest")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer func() { db.Close(); rdb.Close() }()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	generate := func() string {
		t.Helper()
		v, err := randomURL(32)
		if err != nil {
			t.Fatal("cannot generate synthetic credential")
		}
		return v
	}
	signing, key := generate(), make([]byte, 32)
	if _, err := rand.Read(key); err != nil {
		t.Fatal(err)
	}
	newServer := func() *http.ServeMux {
		s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: signing, totpKey: key}
		return s.routes()
	}
	mux := newServer()
	type actor struct {
		id                    int64
		name, email, password string
	}
	actors := map[string]actor{}
	defer func() {
		for _, a := range actors {
			if _, err := db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", a.id); err != nil {
				t.Error("synthetic auth fixture cleanup failed")
			}
		}
	}()
	stamp := uint64(time.Now().UnixNano())
	ip := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", stamp>>48, stamp>>32&65535, stamp>>16&65535, stamp&65535)
	for i, spec := range fixture.Actors {
		a := actor{name: fmt.Sprintf("qa_auth_%d_%d", stamp, i)}
		a.email = a.name + "@example.invalid"
		hash := "!"
		if spec.Password {
			a.password = generate()
			h, err := bcrypt.GenerateFromPassword([]byte(a.password), bcrypt.MinCost)
			if err != nil {
				t.Fatal("synthetic password hashing failed")
			}
			hash = string(h)
		}
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,$3) RETURNING id", a.email, a.name, hash).Scan(&a.id); err != nil {
			t.Fatal(err)
		}
		actors[spec.Role] = a
		if spec.Role == "owner" && strings.Join(spec.Devices, ",") != "phone,desktop,qr-web" {
			t.Fatal("owner device manifest mismatch")
		}
	}
	owner, other, emailOnly := actors["owner"], actors["other"], actors["email-only"]
	// Own exact synthetic subjects, including ticket hashes as they are used.
	// Keep counters throughout the scenario and across the Redis reconnect.
	type rateSubject struct {
		scope, subject string
		window         int64
	}
	rateBuckets := map[rateSubject]int64{}
	ownRate := func(scope, subject string, window time.Duration) {
		t.Helper()
		key := rateSubject{scope, subject, int64(window.Seconds())}
		if _, ok := rateBuckets[key]; ok {
			return
		}
		bucket := time.Now().Unix() / key.window
		if n, err := rdb.Exists(ctx, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, bucket, subject)).Result(); err != nil || n != 0 {
			t.Fatal("auth scenario rate key already exists", err)
		}
		rateBuckets[key] = bucket
	}
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		var keys []string
		for subject, start := range rateBuckets {
			for bucket := start; bucket <= time.Now().Unix()/subject.window; bucket++ {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", subject.scope, bucket, subject.subject))
			}
		}
		if len(keys) == 0 {
			return
		}
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("auth scenario rate cleanup incomplete", err)
		}
	}()
	rateIP := clientIP(&http.Request{RemoteAddr: ip}, nil)
	for _, scope := range []string{"login-ip", "2fa-manage-ip", "2fa-verify-ip", "password-change-ip"} {
		ownRate(scope, rateIP, 10*time.Minute)
	}
	for _, subject := range []string{owner.email, other.email, emailOnly.email, "missing_" + owner.name} {
		ownRate("login-email", subject, 10*time.Minute)
	}
	for _, scope := range []string{"2fa-account", "2fa-setup", "password-change-account"} {
		ownRate(scope, fmt.Sprint(owner.id), 10*time.Minute)
	}
	for _, scope := range []string{"qr-start-ip", "qr-poll-ip"} {
		ownRate(scope, rateIP, qrLoginTTL)
	}
	for _, id := range []int64{owner.id, other.id} {
		for _, scope := range []string{"qr-scan-user", "qr-decision-user"} {
			ownRate(scope, fmt.Sprint(id), qrLoginTTL)
		}
	}
	sessionKeys := map[string]struct{}{}
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		keys := make([]string, 0, len(sessionKeys))
		for k := range sessionKeys {
			keys = append(keys, k)
		}
		if len(keys) > 0 {
			if err := rdb.Del(cleanup, keys...).Err(); err != nil {
				t.Error("synthetic auth session key cleanup failed")
			}
		}
	}()
	type reply struct {
		Token                  string
		RefreshToken           string
		Ticket                 string
		TwoFactorRequired      bool
		Secret                 string
		RecoveryCodes          []string
		RecoveryCodesRemaining int
		Enabled                bool
		QRCode                 string
		WebSecret              string
		Status                 string
		Error                  string
		User                   user
	}
	calls := 0
	request := func(method, path, device, access string, body any, want int) *httptest.ResponseRecorder {
		t.Helper()
		raw, err := json.Marshal(body)
		if body == nil {
			raw = nil
		}
		if err != nil {
			t.Fatal("fixture request encoding failed")
		}
		r := httptest.NewRequest(method, path, bytes.NewReader(raw)).WithContext(ctx)
		r.RemoteAddr = ip
		r.Header.Set("User-Agent", device)
		if access != "" {
			r.Header.Set("Authorization", "Bearer "+access)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		calls++
		if w.Code != want {
			t.Fatalf("%s %s status=%d want=%d", method, path, w.Code, want)
		}
		return w
	}
	decode := func(w *httptest.ResponseRecorder) reply {
		t.Helper()
		var v reply
		if json.Unmarshal(w.Body.Bytes(), &v) != nil {
			t.Fatal("invalid auth response JSON")
		}
		// Retain only session IDs issued to the fixture, including revoked rows.
		if v.Token != "" {
			claims, err := authx.Parse(signing, v.Token)
			if err != nil || claims.SessionID == "" {
				t.Fatal("invalid issued fixture session")
			}
			if claims.UserID != owner.id && claims.UserID != other.id && claims.UserID != emailOnly.id {
				t.Fatal("issued session does not belong to fixture")
			}
			for _, state := range []string{"active", "revoked"} {
				sessionKeys[fmt.Sprintf("chatnet:auth:session:%s:%d:%s", state, claims.UserID, claims.SessionID)] = struct{}{}
			}
		}
		return v
	}
	post := func(path, device, access string, body any, want int) *httptest.ResponseRecorder {
		t.Helper()
		return request("POST", "/api/auth/"+path, device, access, body, want)
	}
	login := func(a actor, field, identifier, device, password string, want int) reply {
		t.Helper()
		w := post("login", device, "", map[string]string{field: identifier, "password": password}, want)
		v := decode(w)
		if want == 200 && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("login response cacheable")
		}
		if want != 200 && (v.Token != "" || v.RefreshToken != "" || v.Ticket != "") {
			t.Fatal("failed login issued credentials")
		}
		if v.Token != "" && v.User.ID != a.id {
			t.Fatal("login identity mismatch")
		}
		return v
	}
	sessionID := func(v reply, a actor) string {
		t.Helper()
		claims, err := authx.Parse(signing, v.Token)
		if err != nil || claims.UserID != a.id || claims.SessionID == "" || len(v.RefreshToken) != 43 {
			t.Fatal("invalid session binding")
		}
		return claims.SessionID
	}
	status := func(v reply, want int) {
		t.Helper()
		request("GET", "/api/auth/session/status", "phone", v.Token, nil, want)
	}
	refresh := func(v reply, want int) reply {
		t.Helper()
		w := post("refresh", "phone", "", map[string]string{"refreshToken": v.RefreshToken}, want)
		if w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("refresh response cacheable")
		}
		return decode(w)
	}
	list := func(v reply, expected map[string]bool) {
		t.Helper()
		w := post("sessions/list", "phone", "", map[string]string{"refreshToken": v.RefreshToken}, 200)
		var got []managedSession
		if json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got) != len(expected) {
			t.Fatal("session list cardinality mismatch")
		}
		if bytes.Contains(w.Body.Bytes(), []byte(v.RefreshToken)) || bytes.Contains(w.Body.Bytes(), []byte(sessionHash(v.RefreshToken))) {
			t.Fatal("session list exposed refresh credential")
		}
		seen := map[string]bool{}
		for _, item := range got {
			current, ok := expected[item.ID]
			if !ok || seen[item.ID] || item.Current != current || item.ExpiresAt.IsZero() {
				t.Fatal("session list isolation/current marker mismatch")
			}
			seen[item.ID] = true
		}
	}
	bad := login(owner, "email", owner.email, "phone", generate(), 401).Error
	if bad == "" || login(emailOnly, "email", emailOnly.email, "phone", generate(), 401).Error != bad || login(actor{}, "identifier", "missing_"+owner.name, "phone", generate(), 401).Error != bad {
		t.Fatal("invalid credentials reveal account state")
	}
	phone := login(owner, "email", strings.ToUpper(owner.email), "phone", owner.password, 200)
	desktop := login(owner, "identifier", strings.ToUpper(owner.name), "desktop", owner.password, 200)
	foreign := login(other, "email", other.email, "other-phone", other.password, 200)
	phoneID, desktopID, foreignID := sessionID(phone, owner), sessionID(desktop, owner), sessionID(foreign, other)
	if phoneID == desktopID || phoneID == foreignID || phone.RefreshToken == desktop.RefreshToken {
		t.Fatal("devices share credentials")
	}
	status(phone, 204)
	status(desktop, 204)
	status(foreign, 204)
	list(phone, map[string]bool{phoneID: true, desktopID: false})
	list(foreign, map[string]bool{foreignID: true})
	var expiry time.Time
	if err := db.QueryRow(ctx, "SELECT expires_at FROM auth_sessions WHERE session_id=$1", phoneID).Scan(&expiry); err != nil {
		t.Fatal(err)
	}
	for range 2 {
		v := refresh(phone, 200)
		if v.RefreshToken != phone.RefreshToken || sessionID(v, owner) != phoneID {
			t.Fatal("fixed-expiry refresh compatibility changed")
		}
	}
	var after time.Time
	if err := db.QueryRow(ctx, "SELECT expires_at FROM auth_sessions WHERE session_id=$1", phoneID).Scan(&after); err != nil || !after.Equal(expiry) {
		t.Fatal("refresh extended session expiry")
	}
	post("sessions/revoke", "phone", "", map[string]string{"refreshToken": phone.RefreshToken, "sessionId": foreignID}, 404)
	status(foreign, 204)
	setup := decode(post("2fa/setup", "phone", phone.Token, map[string]string{}, 200))
	secret, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Secret)
	if err != nil || len(secret) == 0 {
		t.Fatal("invalid authenticator setup")
	}
	enabled := decode(post("2fa/enable", "phone", phone.Token, map[string]string{"code": totpCode(secret, time.Now().Unix()/30, 6)}, 200))
	if !enabled.Enabled || len(enabled.RecoveryCodes) != fixture.RecoveryCodes {
		t.Fatal("2FA enrollment failed")
	}
	ticket := func() string {
		t.Helper()
		v := login(owner, "identifier", owner.name, "desktop", owner.password, 200)
		if !v.TwoFactorRequired || v.Ticket == "" || v.Token != "" || v.RefreshToken != "" {
			t.Fatal("2FA password bypass")
		}
		return v.Ticket
	}
	first, second := ticket(), ticket()
	verify := func(ticket, code string, want int) reply {
		t.Helper()
		ownRate("2fa-ticket", twoFactorHash("ticket", ticket), twoFactorTTL)
		return decode(post("2fa/verify", "desktop", "", map[string]string{"ticket": ticket, "code": code}, want))
	}
	recovered := verify(first, enabled.RecoveryCodes[0], 200)
	recoveredID := sessionID(recovered, owner)
	verify(first, enabled.RecoveryCodes[0], 410)
	verify(second, enabled.RecoveryCodes[0], 401)
	status(recovered, 204)
	// QR approval from the authenticated phone must create one independent session.
	q := decode(post("qr/start", "qr-web", "", nil, 201))
	if q.QRCode == "" || q.WebSecret == "" || q.QRCode == q.WebSecret {
		t.Fatal("invalid QR fixture")
	}
	defer func() {
		if err := rdb.Del(context.Background(), qrKey(q.QRCode)).Err(); err != nil {
			t.Error("synthetic QR cleanup failed")
		}
	}()
	pollBody := map[string]string{"qrCode": q.QRCode, "webSecret": q.WebSecret}
	if v := decode(post("qr/poll", "qr-web", "", pollBody, 200)); v.Status != "pending" || v.Token != "" {
		t.Fatal("QR pending issued session")
	}
	post("qr/poll", "qr-web", "", map[string]string{"qrCode": q.QRCode, "webSecret": generate()}, 404)
	post("qr/scan", "phone", phone.Token, map[string]string{"qrCode": q.QRCode}, 200)
	decision := map[string]any{"qrCode": q.QRCode, "allow": true}
	post("qr/decision", "phone", foreign.Token, decision, 409)
	post("qr/decision", "phone", phone.Token, decision, 200)
	web := decode(post("qr/poll", "qr-web", "", pollBody, 200))
	webID := sessionID(web, owner)
	post("qr/poll", "qr-web", "", pollBody, 409)
	status(web, 204)
	list(phone, map[string]bool{phoneID: true, desktopID: false, recoveredID: false, webID: false})
	post("sessions/revoke", "phone", "", map[string]string{"refreshToken": phone.RefreshToken, "sessionId": desktopID}, 204)
	status(desktop, 401)
	refresh(desktop, 401)
	pending := ticket()
	newPassword := generate()
	change := map[string]string{"currentPassword": owner.password, "newPassword": newPassword}
	request("PUT", "/api/auth/password", "phone", phone.Token, change, 401)
	change["twoFactorCode"] = enabled.RecoveryCodes[1]
	request("PUT", "/api/auth/password", "phone", phone.Token, change, 200)
	verify(pending, enabled.RecoveryCodes[2], 410)
	for _, v := range []reply{desktop, recovered, web} {
		status(v, 401)
		refresh(v, 401)
	}
	status(phone, 204)
	status(foreign, 204)
	login(owner, "email", owner.email, "phone", owner.password, 401)
	owner.password = newPassword
	afterChange := login(owner, "email", owner.email, "phone", owner.password, 200)
	if !afterChange.TwoFactorRequired || afterChange.Token != "" || afterChange.Ticket == "" {
		t.Fatal("new password did not require second factor")
	}
	for role, want := range fixture.ExpectedActiveSessionsBeforeRestart {
		var got int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1 AND expires_at>NOW()", actors[role].id).Scan(&got); err != nil || got != want {
			t.Fatalf("durable session count for %s mismatch: %d want %d", role, got, want)
		}
	}
	// Reopen connections and replay the existing migrations with the same auth keys.
	fresh, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	db.Close()
	db = fresh
	rdb.Close()
	rdb = redis.NewClient(&redis.Options{Addr: addr})
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	mux = newServer()
	for _, v := range []reply{desktop, recovered, web} {
		status(v, 401)
		refresh(v, 401)
	}
	status(phone, 204)
	status(foreign, 204)
	list(phone, map[string]bool{phoneID: true})
	list(foreign, map[string]bool{foreignID: true})
	if v := refresh(phone, 200); sessionID(v, owner) != phoneID || v.RefreshToken != phone.RefreshToken {
		t.Fatal("valid session lost after restart")
	}
	state := decode(request("GET", "/api/auth/2fa", "phone", phone.Token, nil, 200))
	if !state.Enabled || state.RecoveryCodesRemaining != fixture.RecoveryCodes-2 || len(state.RecoveryCodes) != 0 {
		t.Fatal("second factor state lost or exposed")
	}
	// A ticket issued before restart remains usable with a fresh TOTP, once.
	var lastStep int64
	if err := db.QueryRow(ctx, "SELECT last_totp_step FROM user_two_factor WHERE user_id=$1", owner.id).Scan(&lastStep); err != nil {
		t.Fatal(err)
	}
	step := time.Now().Unix() / 30
	if step <= lastStep {
		step = lastStep + 1
	}
	newCode := totpCode(secret, step, 6)
	reauthenticated := verify(afterChange.Ticket, newCode, 200)
	newID := sessionID(reauthenticated, owner)
	verify(afterChange.Ticket, newCode, 410)
	status(reauthenticated, 204)
	list(phone, map[string]bool{phoneID: true, newID: false})
	post("sessions/revoke-others", "phone", "", map[string]string{"refreshToken": phone.RefreshToken}, 204)
	status(reauthenticated, 401)
	refresh(reauthenticated, 401)
	list(phone, map[string]bool{phoneID: true})
	post("logout", "phone", "", map[string]string{"refreshToken": phone.RefreshToken}, 204)
	post("logout", "phone", "", map[string]string{"refreshToken": phone.RefreshToken}, 204)
	status(phone, 401)
	refresh(phone, 401)
	status(foreign, 204)
	list(foreign, map[string]bool{foreignID: true})
	for _, sid := range []string{phoneID, desktopID, recoveredID, webID, newID} {
		ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", owner.id, sid)).Result()
		if err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
			t.Fatal("revocation marker must outlive access token", err)
		}
	}
	if n, err := rdb.Exists(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", other.id, foreignID)).Result(); err != nil || n != 0 {
		t.Fatal("unrelated session revoked", err)
	}
	t.Logf("standard auth: %d HTTP checks, 3 synthetic accounts, 6 independent sessions across both accounts, migration replay and persisted second-factor recovery state", calls)
}
