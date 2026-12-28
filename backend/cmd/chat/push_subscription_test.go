package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestPushSubscriptionOwnershipIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	const secret = "push-subscription-fixture"
	var users [2]int64
	var tokens, sessions [2]string
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range users {
		name := "push_" + strings.ReplaceAll(uuid.NewString(), "-", "")
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		id := users[i]
		t.Cleanup(func() {
			clean, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(clean, "DELETE FROM users WHERE id=$1", id); err != nil {
				t.Error(err)
			}
		})
		sessions[i] = uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name, id, sessions[i])
		tokens[i], err = authx.Sign(secret, id, name, name, sessions[i])
		if err != nil {
			t.Fatal(err)
		}
		exec("INSERT INTO user_preferences(user_id,app_locale) VALUES($1,$2)", id, []string{"vi", "en"}[i])
	}
	type pushPayload struct {
		IDs      []string          `json:"include_subscription_ids"`
		Contents map[string]string `json:"contents"`
		Data     map[string]string `json:"data"`
	}
	var calls []pushPayload
	providerStatus := 200
	old := http.DefaultTransport
	http.DefaultTransport = safetyMockTransport(func(r *http.Request) (*http.Response, error) {
		if r.Method != "POST" || r.URL.Host != "api.onesignal.com" || r.URL.Path != "/notifications" {
			return nil, fmt.Errorf("unexpected fixture transport target")
		}
		var p pushPayload
		if err := json.NewDecoder(io.LimitReader(r.Body, 64*1024)).Decode(&p); err != nil {
			return nil, err
		}
		calls = append(calls, p)
		return &http.Response{StatusCode: providerStatus, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(`{"id":"fixture-push"}`))}, nil
	})
	defer func() { http.DefaultTransport = old }()
	s := &server{db: db}
	mux := http.NewServeMux()
	for route, h := range map[string]http.HandlerFunc{
		"POST /api/push/subscription":   s.upsertPushSubscription,
		"DELETE /api/push/subscription": s.deletePushSubscription,
		"POST /api/push/test":           s.testPushNotification,
	} {
		mux.Handle(route, authx.SessionMiddleware(secret, db, h))
	}
	call := func(actor int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != want {
			t.Fatalf("%s %s actor %d: status=%d want=%d", method, path, actor, w.Code, want)
		}
		return w.Body.Bytes()
	}
	const sub, send = "/api/push/subscription", "/api/push/test"
	body := func(id string) string { return fmt.Sprintf(`{"subscriptionId":%q}`, id) }
	a, b, c := uuid.NewString(), uuid.NewString(), uuid.NewString()
	call(-1, "POST", sub, body(a), 401)
	call(-1, "POST", send, "", 401)
	call(0, "POST", send, "", 503)
	s.push = onesignalx.New("fixture-app", "fixture-key")
	call(0, "POST", send, "", 409)
	call(0, "POST", sub, "{", 400)
	call(0, "POST", sub, body(" "), 400)
	call(0, "POST", sub, body("invalid-uuid"), 400)
	call(0, "POST", sub, body(" "+a+" "), 200)
	call(0, "POST", sub, body(a), 200)
	call(0, "POST", sub, body(b), 200)
	call(1, "POST", sub, body(c), 200)
	call(1, "DELETE", sub, body(a), 200)
	call(1, "DELETE", sub, "{", 400)

	checkRecipients := func(actor int, status int, wantText string, wantIDs ...string) {
		t.Helper()
		before := len(calls)
		raw := call(actor, "POST", send, "", status)
		if len(calls) != before+1 {
			t.Fatal("expected exactly one mock delivery")
		}
		p := calls[before]
		slices.Sort(p.IDs)
		slices.Sort(wantIDs)
		if !slices.Equal(p.IDs, wantIDs) || p.Data["type"] != "push.test" || p.Contents["en"] != wantText {
			t.Fatal("wrong recipients or locale")
		}
		if status == 200 {
			var result struct {
				OK         bool
				Recipients int
			}
			if json.Unmarshal(raw, &result) != nil || !result.OK || result.Recipients != len(wantIDs) {
				t.Fatal("wrong response recipient count")
			}
		}
	}
	const vi = "Thông báo ChatNet đang hoạt động."
	const en = "ChatNet notifications are working."
	checkRecipients(0, 200, vi, a, b)
	checkRecipients(1, 200, en, c)
	exec("CREATE FUNCTION fixture_push_delete_failure() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture write failed'; END $$")
	defer exec("DROP FUNCTION fixture_push_delete_failure()")
	exec(fmt.Sprintf("CREATE TRIGGER fixture_push_delete_failure BEFORE DELETE ON push_subscriptions FOR EACH ROW WHEN (OLD.user_id=%d AND OLD.subscription_id='%s'::uuid) EXECUTE FUNCTION fixture_push_delete_failure()", users[0], a))
	func() {
		defer exec("DROP TRIGGER fixture_push_delete_failure ON push_subscriptions")
		call(0, "DELETE", sub, body(a), 500)
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM push_subscriptions WHERE user_id=$1 AND subscription_id=$2", users[0], a).Scan(&count); err != nil || count != 1 {
			t.Fatal("failed delete changed subscription", count, err)
		}
	}()
	call(0, "DELETE", sub, body(a), 200)
	call(0, "DELETE", sub, body(a), 200)
	providerStatus = 500
	checkRecipients(0, 502, vi, b)
	providerStatus = 200
	checkRecipients(0, 200, vi, b)
	checkRecipients(1, 200, en, c)
	exec("DELETE FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid", users[0], sessions[0])
	call(0, "POST", send, "", 401)
	call(0, "DELETE", sub, body(b), 401)
	call(0, "POST", sub, body(a), 401)
	if len(calls) != 5 {
		t.Fatal("unauthorized or invalid request reached transport")
	}
	var count int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM push_subscriptions WHERE (user_id=$1 AND subscription_id=$3::uuid) OR (user_id=$2 AND subscription_id=$4::uuid)", users[0], users[1], b, c).Scan(&count); err != nil || count != 2 {
		t.Fatal("unexpected surviving subscription state", count, err)
	}
	if err := db.QueryRow(ctx, "SELECT count(*) FROM push_subscriptions WHERE user_id=ANY($1::bigint[])", users[:]).Scan(&count); err != nil || count != 2 {
		t.Fatal("unexpected extra subscription", count, err)
	}
}
