package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestTravelTripCoverValidation(t *testing.T) {
	s := &server{}
	ctx := context.Background()
	coast, invalid := "coast", "https://example.invalid/cover"
	for _, tc := range []struct {
		name            string
		in              travelTripWrite
		update, invalid bool
		want            string
	}{
		{name: "legacy client preserves", in: travelTripWrite{}},
		{name: "clear", in: travelTripWrite{ClearCover: true}, update: true},
		{name: "preset", in: travelTripWrite{CoverPreset: &coast}, update: true, want: "coast"},
		{name: "unknown", in: travelTripWrite{CoverPreset: &invalid}, invalid: true},
		{name: "conflicting fields", in: travelTripWrite{CoverPreset: &coast, ClearCover: true}, invalid: true},
		{name: "unverified upload", in: travelTripWrite{CoverImage: &mediax.AttachmentInput{StorageRef: "invalid", Name: "a.png"}}, invalid: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			raw, update, err := s.tripCoverWrite(ctx, 1, tc.in)
			if update != tc.update || (err != nil) != tc.invalid {
				t.Fatalf("update=%v err=%v", update, err)
			}
			got := s.tripCoverRead(1, raw)
			if (tc.want == "" && got != nil) || (tc.want != "" && (got == nil || got.Preset != tc.want)) {
				t.Fatalf("cover=%+v want=%q", got, tc.want)
			}
		})
	}
}

func TestTravelTripCoverPersistence(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("requires a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	const secret = "test-only-trip-cover"
	user := [2]string{}
	ids := [2]int64{}
	token := [2]string{}
	for i := range user {
		user[i] = fmt.Sprintf("trip_cover_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		  VALUES($1,$2,'test',$2) RETURNING id`, user[i]+"@example.invalid", user[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		token[i], err = authx.Sign(secret, ids[i], user[i], user[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("PUT /api/feed/travel/me/trips/{id}", s.putTravelTrip)
	mux.HandleFunc("PUT /api/feed/travel/me/settings", s.updateTravelVisibility)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}/trips", s.listTravelTrips)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}", s.travelSummary)
	handler := authx.Middleware(secret, mux)
	call := func(actor int, method, path, body string, expected int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token[actor])
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, req)
		if w.Code != expected {
			t.Fatalf("%s %s: %d != %d: %s", method, path, w.Code, expected, w.Body.String())
		}
		return w.Body.Bytes()
	}
	tripPath := "/api/feed/travel/me/trips/" + uuid.NewString()
	listPath := "/api/feed/travel/passports/" + user[0] + "/trips"
	date := time.Now().UTC().Format("2006-01-02")
	body := func(shared bool, ext string) string {
		return fmt.Sprintf(`{"title":"Test trip","destination":"Bay","startDate":%q,"endDate":%q,"shared":%t,"current":true%s}`, date, date, shared, ext)
	}
	assertCover := func(raw []byte, preset string) {
		t.Helper()
		var trip travelTrip
		if err := json.Unmarshal(raw, &trip); err != nil {
			t.Fatal(err)
		}
		if (preset == "" && trip.Cover != nil) || (preset != "" && (trip.Cover == nil || trip.Cover.Preset != preset)) {
			t.Fatalf("want preset=%q, got %s", preset, raw)
		}
	}
	assertList := func(raw []byte, want int, preset string) {
		t.Helper()
		var out struct {
			Trips []json.RawMessage `json:"trips"`
		}
		if err := json.Unmarshal(raw, &out); err != nil {
			t.Fatal(err)
		}
		if len(out.Trips) != want {
			t.Fatalf("want %d trips, got %s", want, raw)
		}
		if want > 0 {
			assertCover(out.Trips[0], preset)
		}
	}
	assertCover(call(0, "PUT", tripPath, body(false, `,"coverPreset":"coast"`), 200), "coast")
	assertList(call(0, "GET", listPath, "", 200), 1, "coast")
	call(0, "PUT", "/api/feed/travel/me/settings", `{"visibility":"details"}`, 200)
	assertList(call(1, "GET", listPath, "", 200), 0, "")
	assertCover(call(0, "PUT", tripPath, body(true, ""), 200), "coast")
	assertList(call(1, "GET", listPath, "", 200), 1, "coast")
	var summary struct {
		Current json.RawMessage `json:"currentTrip"`
	}
	if err := json.Unmarshal(call(0, "GET", strings.TrimSuffix(listPath, "/trips"), "", 200), &summary); err != nil {
		t.Fatal(err)
	}
	assertCover(summary.Current, "coast")
	assertCover(call(0, "PUT", tripPath, body(true, `,"clearCover":true`), 200), "")
	assertList(call(0, "GET", listPath, "", 200), 1, "")
	configureAlbumTestStore(t, s)
	imageRef := func(owner int64, filename string) string {
		return fmt.Sprintf(`,"coverImage":{"name":%q,"storageRef":"s3://album/chatnet/feed/%d/%s"}`, filename, owner, filename)
	}
	assertImage := func(raw []byte) {
		t.Helper()
		var trip travelTrip
		if err := json.Unmarshal(raw, &trip); err != nil || trip.Cover == nil || trip.Cover.Preset != "" {
			t.Fatalf("missing image cover: %v", err)
		}
		u, err := url.Parse(trip.Cover.URL)
		if err != nil || u.Path != fmt.Sprintf("/album/chatnet/feed/%d/cover.jpg", ids[0]) || u.Query().Get("X-Amz-Signature") == "" || strings.Contains(string(raw), "storageRef") {
			t.Fatal("invalid signed cover or storage reference exposed")
		}
	}
	assertImageList := func(actor int) {
		t.Helper()
		var out struct {
			Trips []json.RawMessage `json:"trips"`
		}
		if err := json.Unmarshal(call(actor, "GET", listPath, "", 200), &out); err != nil || len(out.Trips) != 1 {
			t.Fatalf("missing shared trip: %v", err)
		}
		assertImage(out.Trips[0])
	}
	assertImage(call(0, "PUT", tripPath, body(true, imageRef(ids[0], "cover.jpg")), 200))
	assertImageList(1)
	// Another account's object and a valid video must not replace the image.
	call(0, "PUT", tripPath, body(true, imageRef(ids[1], "foreign.jpg")), 400)
	call(0, "PUT", tripPath, body(true, imageRef(ids[0], "cover.mp4")), 400)
	assertImageList(0)
	var stored []byte
	if err := db.QueryRow(ctx, `SELECT cover FROM travel_trips WHERE user_id=$1 AND id=$2::uuid`, ids[0], strings.TrimPrefix(tripPath, "/api/feed/travel/me/trips/")).Scan(&stored); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(stored), "X-Amz-") || !strings.Contains(string(stored), fmt.Sprintf("s3://album/chatnet/feed/%d/cover.jpg", ids[0])) {
		t.Fatal("persisted cover missing canonical storage reference or includes temporary signature")
	}
	assertImage(call(0, "PUT", tripPath, body(false, ""), 200))
	assertList(call(1, "GET", listPath, "", 200), 0, "")
	assertImage(call(0, "PUT", tripPath, body(true, ""), 200))
	assertImageList(1)
	assertCover(call(0, "PUT", tripPath, body(true, `,"clearCover":true`), 200), "")
	assertList(call(1, "GET", listPath, "", 200), 1, "")
	t.Run("replace_image_with_preset_and_replay", func(t *testing.T) {
		assertImage(call(0, "PUT", tripPath, body(true, imageRef(ids[0], "cover.jpg")), 200))
		for _, preset := range []string{"heritage", "highlands", "coast"} {
			ext := fmt.Sprintf(`,"coverPreset":%q`, preset)
			assertCover(call(0, "PUT", tripPath, body(true, ext), 200), preset)
			// A legacy client omitting cover data must retain a replaced
			// preset rather than restoring the prior image or clearing it.
			assertCover(call(0, "PUT", tripPath, body(true, ""), 200), preset)
			assertList(call(0, "GET", listPath, "", 200), 1, preset)
			assertList(call(1, "GET", listPath, "", 200), 1, preset)
			var raw string
			if err := db.QueryRow(ctx, `SELECT cover::text FROM travel_trips WHERE user_id=$1 AND id=$2::uuid`, ids[0], strings.TrimPrefix(tripPath, "/api/feed/travel/me/trips/")).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			var stored map[string]string
			if err := json.Unmarshal([]byte(raw), &stored); err != nil || len(stored) != 1 || stored["preset"] != preset {
				t.Fatal("preset replacement retained old image data", err)
			}
		}
		snapshot := func() string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, `SELECT to_jsonb(t)::text FROM travel_trips t WHERE user_id=$1 AND id=$2::uuid`, ids[0], strings.TrimPrefix(tripPath, "/api/feed/travel/me/trips/")).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		before := snapshot()
		for i := 0; i < 2; i++ {
			if err := database.Migrate(ctx, db); err != nil {
				t.Fatal(err)
			}
		}
		if snapshot() != before {
			t.Fatal("migration replay changed trip metadata or cover")
		}
		for _, actor := range []int{0, 1} {
			assertList(call(actor, "GET", listPath, "", 200), 1, "coast")
		}
	})
}
