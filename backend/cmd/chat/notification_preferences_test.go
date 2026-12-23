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
	var tokens [2]string
	for i := range users {
		n := fmt.Sprintf("notifpref_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, n+"@example.invalid", n).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], err = authx.Sign("synthetic-test", users[i], n, n)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/preferences/notifications", authx.Middleware("synthetic-test", http.HandlerFunc(s.getNotificationPreferences)))
	mux.Handle("PUT /api/preferences/notifications", authx.Middleware("synthetic-test", http.HandlerFunc(s.putNotificationPreferences)))
	req := func(actor int, method, body string, want int) onesignalx.Preferences {
		t.Helper()
		r := httptest.NewRequest(method, "/api/preferences/notifications", strings.NewReader(body))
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
	req(-1, "GET", "", 401)
	req(-1, "PUT", notificationBodyTest, 401)
	if got := req(0, "GET", "", 200); got != onesignalx.DefaultPreferences() {
		t.Fatalf("legacy defaults %+v", got)
	}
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
	if got := req(0, "PUT", disabled, 200); got.TravelActivity {
		t.Fatal("travel category not disabled")
	}
	if got := req(0, "PUT", notificationBodyTest, 200); got.TravelActivity {
		t.Fatal("legacy PUT reset travel category")
	}
	if got := req(1, "GET", "", 200); !got.TravelActivity {
		t.Fatal("another user setting changed")
	}
	orderDisabled := strings.Replace(notificationBodyTest, `"directMessages":false`, `"directMessages":false,"orderActivity":false`, 1)
	if got := req(0, "PUT", orderDisabled, 200); got.OrderActivity || got.TravelActivity {
		t.Fatal("order preference or travel preservation failed")
	}
	if got := req(0, "PUT", notificationBodyTest, 200); got.OrderActivity || got.TravelActivity {
		t.Fatal("legacy PUT reset optional categories")
	}
	if got := req(1, "GET", "", 200); !got.OrderActivity {
		t.Fatal("other account preference changed")
	}
}
