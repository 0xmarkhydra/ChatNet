package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/gorilla/websocket"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestCallTranslationSettingsIntegration(t *testing.T) {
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
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal("repeat migration", err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var ids [2]int64
	var tokens, sessionIDs [2]string
	for i := range ids {
		name := fmt.Sprintf("translation_settings_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sessionIDs[i] = uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sessionIDs[i])
		defer rdb.Del(context.Background(), fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sessionIDs[i]), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sessionIDs[i]))
		tokens[i], err = authx.Sign("settings-fixture", ids[i], name, name, sessionIDs[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	// Remove rate buckets only for these disposable accounts, including a
	// minute boundary while the test is running. Run before Redis closes.
	firstBucket := time.Now().Unix() / 60
	defer func() {
		lastBucket := time.Now().Unix() / 60
		for bucket := firstBucket; bucket <= lastBucket; bucket++ {
			for _, id := range ids {
				for _, scope := range []string{"call-translation-ticket", "call-translation-consent-grant"} {
					key := fmt.Sprintf("chatnet:rate:%s:%d:u:%d", scope, bucket, id)
					if err := rdb.Del(context.Background(), key).Err(); err != nil {
						t.Error("fixture rate key cleanup", err)
					}
				}
			}
		}
	}()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}}
	mux := http.NewServeMux()
	path := "/api/calls/translation/settings"
	for route, h := range map[string]http.HandlerFunc{"GET " + path: s.getCallTranslationSettings, "PUT " + path: s.putCallTranslationSettings, "GET /api/calls/translation/languages": s.callTranslationLanguages, "POST /api/calls/{id}/translation-session": s.createCallTranslationSession, "GET /api/calls/{id}/translation-consent": s.getCallTranslationConsent, "POST /api/calls/{id}/translation-consent": s.setCallTranslationConsent} {
		mux.Handle(route, authx.Middleware("settings-fixture", h))
	}
	requestWithToken := func(token, method, path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := requestWithToken(tokens[actor], method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	settings := func(actor int, method, body string) callTranslationSettings {
		t.Helper()
		var v callTranslationSettings
		if e := json.Unmarshal(call(actor, method, path, body, 200), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	if v := settings(0, "GET", ""); v != defaultCallTranslationSettings() {
		t.Fatalf("default %+v", v)
	}
	snapshot := func(actor int) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY user_id),'[]')::text FROM call_translation_settings s WHERE user_id=$1`, ids[actor]).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(event, body string) {
		t.Helper()
		before, peer := snapshot(0), snapshot(1)
		oldSettings := settings(0, "GET", "")
		name := fmt.Sprintf("fixture_translation_settings_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture translation settings commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON call_translation_settings DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", name, event, ids[0], name))
		defer exec("DROP TRIGGER " + name + " ON call_translation_settings")
		call(0, "PUT", path, body, 503)
		if snapshot(0) != before || snapshot(1) != peer || settings(0, "GET", "") != oldSettings {
			t.Fatal("failed settings commit changed durable or visible preferences")
		}
	}
	want := callTranslationSettings{true, "en", "zh-Hans", 23, false, false, "speaker"}
	const initial = `{"autoStart":true,"spokenLanguage":"en","targetLanguage":"zh-Hans","duckingDb":23,"bilingualSubtitles":false,"noiseCancellation":false,"audioOutput":"speaker"}`
	failCommit("INSERT", initial)
	if v := settings(0, "PUT", initial); v != want {
		t.Fatalf("saved %+v", v)
	}
	if v := settings(0, "GET", ""); v != want {
		t.Fatal("not persisted")
	}
	for _, bad := range []string{`{"targetLanguage":"xx"}`, `{"spokenLanguage":"auto-invalid"}`, `{"duckingDb":31}`, `{"audioOutput":"AirPods Pro"}`, `{"consent":true}`} {
		call(0, "PUT", path, bad, 400)
	}
	if v := settings(0, "GET", ""); v != want {
		t.Fatal("invalid update changed settings")
	}
	failCommit("UPDATE", `{"targetLanguage":"ko"}`)
	want.TargetLanguage = "ko"
	if v := settings(0, "PUT", `{"targetLanguage":"ko"}`); v != want {
		t.Fatal("partial update lost other fields")
	}
	if v := settings(1, "GET", ""); v != defaultCallTranslationSettings() {
		t.Fatal("settings leaked across accounts")
	}
	if v := settings(1, "PUT", `{"autoStart":true}`); !v.AutoStart {
		t.Fatal("auto start failed")
	}
	// Two authenticated devices change disjoint fields while the existing
	// row is locked. Both updates must survive without touching a peer.
	peer := snapshot(1)
	second, err := authx.Sign("settings-fixture", ids[0], "fixture-device", "fixture-device", "fixture-session-second")
	if err != nil {
		t.Fatal(err)
	}
	held, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer held.Rollback(context.Background())
	var holder int
	if err = held.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if _, err = held.Exec(ctx, "SELECT user_id FROM call_translation_settings WHERE user_id=$1 FOR UPDATE", ids[0]); err != nil {
		t.Fatal(err)
	}
	results := make(chan *httptest.ResponseRecorder, 2)
	go func() { results <- requestWithToken(tokens[0], "PUT", path, `{"duckingDb":7}`) }()
	go func() { results <- requestWithToken(second, "PUT", path, `{"audioOutput":"earpiece"}`) }()
	for {
		select {
		case w := <-results:
			t.Fatalf("settings write bypassed row lock: %d", w.Code)
		default:
		}
		var waiters, direct int
		if err = db.QueryRow(ctx, `SELECT count(*),count(*) FILTER (WHERE $1::int=ANY(pg_blocking_pids(pid)))
 FROM pg_stat_activity WHERE query LIKE 'INSERT INTO call_translation_settings%' AND cardinality(pg_blocking_pids(pid))>0`, holder).Scan(&waiters, &direct); err != nil {
			t.Fatal(err)
		}
		if waiters == 2 && direct >= 1 {
			break
		}
		select {
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		case <-time.After(5 * time.Millisecond):
		}
	}
	if err = held.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	for range 2 {
		select {
		case w := <-results:
			if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" {
				t.Fatalf("concurrent settings result: %d", w.Code)
			}
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		}
	}
	want.DuckingDB, want.AudioOutput = 7, "earpiece"
	for _, token := range []string{tokens[0], second} {
		w := requestWithToken(token, "GET", path, "")
		var v callTranslationSettings
		if w.Code != 200 || w.Header().Get("Cache-Control") != "no-store" || json.Unmarshal(w.Body.Bytes(), &v) != nil || v != want {
			t.Fatal("device did not observe both partial updates")
		}
	}
	if snapshot(1) != peer {
		t.Fatal("concurrent settings changed peer account")
	}
	// Each advertised language must be unique and canonical. Common aliases
	// must round-trip through settings without changing unrelated preferences
	// or giving another account a different catalog.
	catalogPath := "/api/calls/translation/languages"
	wantCodes := make(map[string]bool)
	for _, code := range supportedGeminiLiveLanguages {
		wantCodes[code] = true
	}
	for _, code := range []string{"vi", "en", "ja", "ko", "zh-Hans", "zh-Hant", "fil", "pt-BR", "pt-PT"} {
		if !wantCodes[code] {
			t.Fatalf("required language missing: %s", code)
		}
	}
	for _, token := range []string{tokens[0], second, tokens[1]} {
		w := requestWithToken(token, "GET", catalogPath, "")
		var catalog struct {
			Languages []string `json:"languages"`
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &catalog) != nil || len(catalog.Languages) != len(wantCodes) {
			t.Fatal("unexpected language catalog")
		}
		seen := make(map[string]bool, len(catalog.Languages))
		for _, code := range catalog.Languages {
			if !wantCodes[code] || seen[code] || interpretationLanguage(code) != code {
				t.Fatalf("noncanonical or repeated catalog item %q", code)
			}
			seen[code] = true
		}
	}
	for _, pair := range []struct {
		spoken, target, wantSpoken, wantTarget string
	}{
		{" ZH ", " PT ", "zh-Hans", "pt-BR"},
		{" TL ", "zh-hant", "fil", "zh-Hant"},
		{"pt-PT", " JA ", "pt-PT", "ja"},
	} {
		payload, e := json.Marshal(map[string]string{"spokenLanguage": pair.spoken, "targetLanguage": pair.target})
		if e != nil {
			t.Fatal(e)
		}
		expected := want
		expected.SpokenLanguage, expected.TargetLanguage = pair.wantSpoken, pair.wantTarget
		if v := settings(0, "PUT", string(payload)); v != expected {
			t.Fatal("language alias did not save canonically")
		}
		w := requestWithToken(second, "GET", path, "")
		var v callTranslationSettings
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &v) != nil || v != expected {
			t.Fatal("language setting did not synchronize")
		}
	}
	if v := settings(0, "PUT", fmt.Sprintf(`{"spokenLanguage":%q,"targetLanguage":%q}`, want.SpokenLanguage, want.TargetLanguage)); v != want || snapshot(1) != peer {
		t.Fatal("language changes affected unrelated settings")
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','translation settings fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
	id, e := secureID("call_", 16)
	if e != nil {
		t.Fatal(e)
	}
	rn, e := secureID("cn_", 16)
	if e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room) VALUES($1,$2,$3,'audio','active',$4)", id, room, ids[0], rn)
	exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',NOW())", id, ids[0], ids[1])
	// The endpoint checks provider configuration before consent. A synthetic key
	// reaches the consent check, without ever opening a provider connection.
	t.Setenv("GEMINI_API_KEY", "synthetic-test-only")
	session := "/api/calls/" + id + "/translation-session"
	for i := range ids {
		if n, e := rdb.Exists(ctx, translationConsentKey(id, ids[i])).Result(); e != nil || n != 0 {
			t.Fatal("preference created consent", e)
		}
		out := call(i, "POST", session, fmt.Sprintf(`{"targetLanguage":"vi","speakerId":%q}`, participantIdentity(ids[1-i])), 403)
		if !strings.Contains(string(out), "has not consented") {
			t.Fatal("consent check was bypassed")
		}
	}

	consent := "/api/calls/" + id + "/translation-consent"
	decision := func(actor int, method, body string, expected bool) {
		t.Helper()
		var result map[string]bool
		if err := json.Unmarshal(call(actor, method, consent, body, 200), &result); err != nil {
			t.Fatal(err)
		}
		if v, exists := result["allowed"]; !exists || v != expected || len(result) != 1 {
			t.Fatalf("unexpected consent decision: %v", result)
		}
	}
	request := fmt.Sprintf(`{"targetLanguage":"zh","speakerId":%q}`, participantIdentity(ids[1]))
	// Reject malformed consent and ticket bodies.
	{
		for _, bad := range []string{"", "{}", "null", `{"allowed":null}`, `{"allowed":"true"}`, `{"allowed":true,"speakerId":"u_42"}`, `{"allowed":true} {}`, `{"allowed":true}` + strings.Repeat(" ", 4096)} {
			call(1, "POST", consent, bad, 400)
		}
		for _, bad := range []string{request + " {}", request + " junk", request + strings.Repeat(" ", 4096), `{"targetLanguage":"xx","speakerId":"u_42"}`} {
			call(0, "POST", session, bad, 400)
		}
		decision(1, "GET", "", false)
	}
	// Consent and ticket scope.
	{
		decision(0, "GET", "", false)
		decision(1, "POST", `{"allowed":true}`, true)
		decision(1, "GET", "", true)
		decision(0, "GET", "", false)
		key := translationConsentKey(id, ids[1])
		defer rdb.Del(context.Background(), key)
		ttl, err := rdb.TTL(ctx, key).Result()
		if err != nil || ttl <= 0 || ttl > translationConsentTTL {
			t.Fatalf("invalid consent TTL: %v, %v", ttl, err)
		}
		call(1, "POST", session, fmt.Sprintf(`{"targetLanguage":"vi","speakerId":%q}`, participantIdentity(ids[1])), 400)
		var issued map[string]string
		if err := json.Unmarshal(call(0, "POST", session, request, 200), &issued); err != nil {
			t.Fatal(err)
		}
		rawTicket := issued["ticket"]
		if len(issued) != 1 || len(rawTicket) != len("cnlt_")+48 || !strings.HasPrefix(rawTicket, "cnlt_") {
			t.Fatal("invalid ticket response")
		}
		ticketKey := translationTicketKey(rawTicket)
		defer rdb.Del(context.Background(), ticketKey)
		raw, err := rdb.Get(ctx, ticketKey).Bytes()
		if err != nil {
			t.Fatal(err)
		}
		var stored translationTicket
		if err := json.Unmarshal(raw, &stored); err != nil {
			t.Fatal(err)
		}
		expected := translationTicket{CallID: id, UserID: ids[0], SessionID: sessionIDs[0], SpeakerID: ids[1], Target: "zh-Hans"}
		if stored != expected {
			t.Fatal("ticket not scoped to call, listener, session, speaker and language")
		}
		ttl, err = rdb.TTL(ctx, ticketKey).Result()
		if err != nil || ttl <= 0 || ttl > translationTicketTTL {
			t.Fatalf("invalid ticket TTL: %v, %v", ttl, err)
		}
		issue := func() string {
			t.Helper()
			var reply map[string]string
			if err := json.Unmarshal(call(0, "POST", session, request, 200), &reply); err != nil || len(reply) != 1 || !strings.HasPrefix(reply["ticket"], "cnlt_") {
				t.Fatal("invalid additional ticket", err)
			}
			return reply["ticket"]
		}
		wrongCallTicket, revokedSessionTicket := issue(), issue()
		leftListenerTicket, leftSpeakerTicket, expiredTicket, quotaTicket := issue(), issue(), issue(), issue()
		defer rdb.Del(context.Background(), translationTicketKey(wrongCallTicket), translationTicketKey(revokedSessionTicket), translationTicketKey(leftListenerTicket), translationTicketKey(leftSpeakerTicket), translationTicketKey(expiredTicket), translationTicketKey(quotaTicket))

		// A ticket issued before withdrawal must be rechecked at the actual
		// WebSocket handshake. Unconfigure the provider before any stream.
		t.Setenv("GEMINI_API_KEY", "")
		mux.HandleFunc("GET /api/calls/{id}/translation-stream", s.streamCallTranslation)
		local := httptest.NewServer(mux)
		defer local.Close()
		dial := func(callID string) *websocket.Conn {
			t.Helper()
			path := "/api/calls/" + callID + "/translation-stream"
			conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(local.URL, "http")+path, http.Header{"Origin": []string{"http://127.0.0.1:5173"}})
			if err != nil {
				t.Fatal(err)
			}
			return conn
		}
		readRejection := func(conn *websocket.Conn, ticket string) (string, error) {
			if err := conn.SetReadDeadline(time.Now().Add(3 * time.Second)); err != nil {
				return "", err
			}
			if err := conn.WriteJSON(map[string]string{"ticket": ticket}); err != nil {
				return "", err
			}
			var event map[string]string
			if err := conn.ReadJSON(&event); err != nil {
				return "", err
			}
			if event["type"] != "error" {
				return "", fmt.Errorf("unexpected stream event")
			}
			return event["message"], nil
		}
		stream := func(callID, ticket, expectedMessage string) {
			t.Helper()
			conn := dial(callID)
			defer conn.Close()
			message, err := readRejection(conn, ticket)
			if err != nil || message != expectedMessage {
				t.Fatal("incorrect stream rejection", err)
			}
			if n, err := rdb.Exists(ctx, translationTicketKey(ticket)).Result(); err != nil || n != 0 {
				t.Fatal("rejected ticket not consumed", n, err)
			}
		}
		// Two already-open sockets attempt to consume the same ticket at
		// maximum active quota. Only one can reach quota enforcement.
		quotaKey := fmt.Sprintf("chatnet:call:translation:active:%s:%d", id, ids[0])
		if err := rdb.Set(ctx, quotaKey, translationSessionLimit, time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
		defer rdb.Del(context.Background(), quotaKey)
		conns := []*websocket.Conn{dial(id), dial(id)}
		for _, conn := range conns {
			defer conn.Close()
		}
		type rejection struct {
			message string
			err     error
		}
		begin := make(chan struct{})
		rejections := make(chan rejection, 2)
		for _, conn := range conns {
			go func(conn *websocket.Conn) {
				<-begin
				message, err := readRejection(conn, quotaTicket)
				rejections <- rejection{message, err}
			}(conn)
		}
		close(begin)
		messages := map[string]int{}
		for range 2 {
			select {
			case r := <-rejections:
				if r.err != nil {
					t.Fatal(r.err)
				}
				messages[r.message]++
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			}
		}
		if len(messages) != 2 || messages["Quá nhiều phiên dịch đang hoạt động."] != 1 || messages["Vé phiên dịch đã hết hạn hoặc đã sử dụng."] != 1 {
			t.Fatal("concurrent ticket did not reach quota exactly once")
		}
		// The handler's deferred decrement may finish just after the frame.
		quotaWait, quotaStop := context.WithTimeout(ctx, time.Second)
		defer quotaStop()
		for {
			n, err := rdb.Get(quotaWait, quotaKey).Int()
			if err != nil {
				t.Fatal(err)
			}
			if n == translationSessionLimit {
				break
			}
			if n != translationSessionLimit+1 {
				t.Fatalf("unexpected quota count %d", n)
			}
			select {
			case <-quotaWait.Done():
				t.Fatal(quotaWait.Err())
			case <-time.After(time.Millisecond):
			}
		}
		if n, err := rdb.Del(ctx, quotaKey).Result(); err != nil || n != 1 {
			t.Fatal("fixture quota cleanup", n, err)
		}
		stream(id, quotaTicket, "Vé phiên dịch đã hết hạn hoặc đã sử dụng.")
		t.Setenv("GEMINI_API_KEY", "synthetic-test-only")
		// Seed only the two adjacent time buckets for this synthetic account,
		// avoiding a flaky 60-second boundary and avoiding unrelated keys.
		bucket := time.Now().Unix() / 60
		keys := []string{}
		for _, b := range []int64{bucket, bucket + 1} {
			k := fmt.Sprintf("chatnet:rate:call-translation-consent-grant:%d:u:%d", b, ids[1])
			keys = append(keys, k)
			if err := rdb.Set(ctx, k, 20, 90*time.Second).Err(); err != nil {
				t.Fatal(err)
			}
		}
		defer rdb.Del(context.Background(), keys...)
		call(1, "POST", consent, `{"allowed":true}`, 429)
		decision(1, "POST", `{"allowed":false}`, false)
		decision(1, "GET", "", false)
		call(0, "POST", session, request, 403)

		t.Setenv("GEMINI_API_KEY", "")
		stream(id, rawTicket, "Người nói chưa đồng ý hoặc đã thu hồi quyền dịch.")
		stream(id, rawTicket, "Vé phiên dịch đã hết hạn hoặc đã sử dụng.")
		stream(id+"-other", wrongCallTicket, "Phiên dịch không hợp lệ.")
		stream(id, wrongCallTicket, "Vé phiên dịch đã hết hạn hoặc đã sử dụng.")
		// A grant cannot outlive either participant's membership in this call.
		for _, tc := range []struct {
			actor           int
			ticket, message string
		}{
			{0, leftListenerTicket, "Bạn không còn quyền tham gia cuộc gọi."},
			{1, leftSpeakerTicket, "Người nói không còn trong cuộc gọi."},
		} {
			exec("UPDATE call_participants SET left_at=NOW() WHERE call_id=$1 AND user_id=$2", id, ids[tc.actor])
			stream(id, tc.ticket, tc.message)
			stream(id, tc.ticket, "Vé phiên dịch đã hết hạn hoặc đã sử dụng.")
			exec("UPDATE call_participants SET left_at=NULL WHERE call_id=$1 AND user_id=$2", id, ids[tc.actor])
		}
		// Shorten only this fixture ticket's TTL; observe real Redis expiry
		// before the handshake rather than sleep for the production TTL.
		expiredKey := translationTicketKey(expiredTicket)
		if ok, err := rdb.PExpire(ctx, expiredKey, time.Millisecond).Result(); err != nil || !ok {
			t.Fatal("fixture ticket expiry", ok, err)
		}
		wait, stop := context.WithTimeout(ctx, time.Second)
		defer stop()
		for {
			n, err := rdb.Exists(wait, expiredKey).Result()
			if err != nil {
				t.Fatal(err)
			}
			if n == 0 {
				break
			}
			select {
			case <-wait.Done():
				t.Fatal(wait.Err())
			case <-time.After(time.Millisecond):
			}
		}
		stream(id, expiredTicket, "Vé phiên dịch đã hết hạn hoặc đã sử dụng.")
		// First stream checked and cached the listener's real session.
		if ok, err := authx.SessionActiveCached(ctx, db, rdb, &authx.Claims{UserID: ids[0], SessionID: sessionIDs[0]}); err != nil || !ok {
			t.Fatal("fixture listener session not active", err)
		}
		exec("DELETE FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid", ids[0], sessionIDs[0])
		if err := authx.InvalidateSessions(ctx, rdb, ids[0], sessionIDs[0]); err != nil {
			t.Fatal(err)
		}
		stream(id, revokedSessionTicket, "Phiên đăng nhập đã hết hạn hoặc bị thu hồi.")
		stream(id, revokedSessionTicket, "Vé phiên dịch đã hết hạn hoặc đã sử dụng.")
		if n, err := rdb.Exists(ctx, quotaKey).Result(); err != nil || n != 0 {
			t.Fatal("denied stream allocated translation quota", n, err)
		}
		t.Setenv("GEMINI_API_KEY", "synthetic-test-only")
	}
	// Departed speakers and ended calls cannot grant consent.
	{
		exec("UPDATE call_participants SET left_at=NOW() WHERE call_id=$1 AND user_id=$2", id, ids[1])
		call(1, "GET", consent, "", 403)
		call(1, "POST", consent, `{"allowed":true}`, 403)
		call(0, "POST", session, request, 403)
		exec("UPDATE call_sessions SET status='ended',ended_at=NOW() WHERE id=$1", id)
		call(0, "GET", consent, "", 403)
		call(0, "POST", consent, `{"allowed":true}`, 403)
	}

}
