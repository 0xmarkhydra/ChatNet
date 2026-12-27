package main

import (
	"context"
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
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

const notificationBodyTest = `{"directMessages":false,"groupMessages":true,"calls":false,"friendRequests":true,"postActivity":false,"showPreview":false,"quietHours":{"enabled":true,"start":"22:00","end":"07:00","timeZone":"Asia/Ho_Chi_Minh"}}`

func TestNotificationPreferencesRequiresWholeBody(t *testing.T) {
	req := func(body string) (onesignalx.Preferences, bool, int) {
		rec := httptest.NewRecorder()
		p, _, _, ok := decodeNotificationPreferences(rec, httptest.NewRequest("PUT", "/api/preferences/notifications", strings.NewReader(body)))
		return p, ok, rec.Code
	}
	p, ok, _ := req(notificationBodyTest)
	if !ok || p.DirectMessages || p.Calls || p.PostActivity || p.ShowPreview || !p.GroupMessages || !p.QuietHours.Enabled {
		t.Fatalf("decoded wrong preferences: %+v", p)
	}
	for _, body := range []string{`{}`, strings.Replace(notificationBodyTest, `"calls":false,`, "", 1), strings.Replace(notificationBodyTest, `"enabled":true,`, "", 1), strings.Replace(notificationBodyTest, `"22:00"`, `"25:00"`, 1), strings.Replace(notificationBodyTest, `"Asia/Ho_Chi_Minh"`, `"invalid"`, 1), notificationBodyTest + " {}", strings.Replace(notificationBodyTest, `"calls":false`, `"calls":null`, 1), strings.Replace(notificationBodyTest, `"calls":false`, `"calls":false,"userId":1`, 1)} {
		if _, ok, status := req(body); ok || status != 400 {
			t.Errorf("invalid payload accepted, code %d", status)
		}
	}
}

func TestNotificationPreferencesIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("requires isolated PostgreSQL")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	var users [2]int64
	var tokens [3]string
	const secret = "notification-preferences-recovery-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, sql, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(id int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	for i := range users {
		n := fmt.Sprintf("notifpref_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, n+"@example.invalid", n).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		tokens[i] = session(users[i], n)
		if i == 0 {
			tokens[2] = session(users[i], n)
		}
	}
	s := &server{db: db, jwtSecret: secret}
	mux := http.NewServeMux()
	mux.Handle("GET /api/preferences/notifications", authx.SessionMiddleware(secret, db, http.HandlerFunc(s.getNotificationPreferences)))
	mux.Handle("PUT /api/preferences/notifications", authx.SessionMiddleware(secret, db, http.HandlerFunc(s.putNotificationPreferences)))
	req := func(actor int, method, body string, want int) onesignalx.Preferences {
		t.Helper()
		r := httptest.NewRequest(method, "/api/preferences/notifications", strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, r)
		if rec.Code != want {
			t.Fatalf("%s actor %d: %d want %d: %s", method, actor, rec.Code, want, rec.Body.String())
		}
		var p onesignalx.Preferences
		if want == 200 {
			if err := json.Unmarshal(rec.Body.Bytes(), &p); err != nil {
				t.Fatal(err)
			}
		}
		return p
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY user_id),'[]')::text FROM notification_preferences p WHERE user_id=ANY($1)`, users[:]).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	views := func() [3]onesignalx.Preferences {
		t.Helper()
		return [3]onesignalx.Preferences{req(0, "GET", "", 200), req(1, "GET", "", 200), req(2, "GET", "", 200)}
	}
	fault := func(change string, actor int, body string) {
		t.Helper()
		before, prior := snapshot(), views()
		name := fmt.Sprintf("notification_pref_commit_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture preferences commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON notification_preferences DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", name, change, users[0], name))
		defer exec("DROP TRIGGER " + name + " ON notification_preferences")
		req(actor, "PUT", body, 500)
		if snapshot() != before || views() != prior {
			t.Fatal("failed preference write changed durable state or device views")
		}
	}
	req(-1, "GET", "", 401)
	req(-1, "PUT", notificationBodyTest, 401)
	if got := req(0, "GET", "", 200); got != onesignalx.DefaultPreferences() {
		t.Fatalf("legacy defaults %+v", got)
	}
	fault("INSERT", 0, notificationBodyTest)
	want := req(0, "PUT", notificationBodyTest, 200)
	if want.DirectMessages || want.ShowPreview || !want.QuietHours.Enabled {
		t.Fatalf("saved incorrect %+v", want)
	}
	if got := req(0, "GET", "", 200); got != want {
		t.Fatalf("round trip %+v", got)
	}
	if got := req(1, "GET", "", 200); got != onesignalx.DefaultPreferences() {
		t.Fatalf("other account changed %+v", got)
	}
	req(0, "PUT", "{}", 400)
	if got := req(0, "GET", "", 200); got != want {
		t.Fatal("invalid write changed prefs")
	}
	disabled := strings.Replace(notificationBodyTest, `"directMessages":false`, `"directMessages":false,"travelActivity":false`, 1)
	fault("UPDATE", 2, disabled)
	if got := req(2, "PUT", disabled, 200); got.TravelActivity {
		t.Fatal("travel category not disabled")
	}
	if got := req(0, "PUT", notificationBodyTest, 200); got.TravelActivity {
		t.Fatal("legacy PUT reset travel category")
	}
	if got := req(1, "GET", "", 200); !got.TravelActivity {
		t.Fatal("another user setting changed")
	}
	orderDisabled := strings.Replace(notificationBodyTest, `"directMessages":false`, `"directMessages":false,"orderActivity":false`, 1)
	fault("UPDATE", 0, orderDisabled)
	if got := req(0, "PUT", orderDisabled, 200); got.OrderActivity || got.TravelActivity {
		t.Fatal("order preference or travel preservation failed")
	}
	if got := req(0, "PUT", notificationBodyTest, 200); got.OrderActivity || got.TravelActivity {
		t.Fatal("legacy PUT reset optional categories")
	}
	if got := req(1, "GET", "", 200); !got.OrderActivity {
		t.Fatal("other account preference changed")
	}
	peer := req(1, "PUT", notificationBodyTest, 200)
	legacyChange := strings.Replace(notificationBodyTest, `"directMessages":false`, `"directMessages":true`, 1)
	legacyChange = strings.Replace(legacyChange, `"22:00"`, `"23:00"`, 1)
	fault("UPDATE", 2, legacyChange)
	updated := req(2, "PUT", legacyChange, 200)
	if !updated.DirectMessages || updated.TravelActivity || updated.OrderActivity || updated.QuietHours.Start != "23:00" {
		t.Fatal("legacy device lost newer category settings")
	}
	got := views()
	if got[0] != updated || got[2] != updated || got[1] != peer {
		t.Fatal("device sync or account isolation changed")
	}
	beforeMigration := snapshot()
	if e := database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if snapshot() != beforeMigration || views() != got {
		t.Fatal("migration replay reset notification preferences")
	}
}
