package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func badgeByID(t *testing.T, list []traveldomain.Badge, id string) traveldomain.Badge {
	t.Helper()
	for _, b := range list {
		if b.ID == id {
			return b
		}
	}
	t.Fatalf("missing badge %s", id)
	return traveldomain.Badge{}
}

func TestTravelPinnedBadgeIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	name := fmt.Sprintf("badge_%d", time.Now().UnixNano())
	var id int64
	if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	srv := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/feed/travel/passports/{username}", srv.travelSummary)
	mux.HandleFunc("PUT /api/feed/travel/me/pinned-badge", srv.updateTravelPinnedBadge)
	handler := authx.Middleware("badge-test", mux)
	request := func(method, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		token, err := authx.Sign("badge-test", id, name, name)
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s: expected %d got %d: %s", method, path, status, rec.Code, rec.Body.String())
		}
		return rec
	}
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"first_checkin"}`, 400)
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"east_asia","x":1}`, 400)
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"east_asia"}`, 200)
	var stored, visibility string
	if err = db.QueryRow(ctx, `SELECT pinned_badge,visibility FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&stored, &visibility); err != nil || stored != "east_asia" || visibility != "counts" {
		t.Fatalf("stored %q %q %v", stored, visibility, err)
	}
	var out travelPassport
	if err = json.Unmarshal(request("GET", "/api/feed/travel/passports/"+name, "", 200).Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	// A locked badge is never shown as pinned, and the owner still sees all
	// six badges and the level with no check-ins.
	if out.PinnedBadge != "" || len(out.BadgeProgress) != 6 || out.Level == nil || out.Level.XP != 0 {
		t.Fatalf("summary %+v", out)
	}
	// Ẩm thực: whole-word #amthuc on public check-ins only.
	base := time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC)
	post := func(content, visibility string, at time.Time) int64 {
		t.Helper()
		var postID int64
		if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,created_at) VALUES($1,$2,$3,$4) RETURNING id`, id, content, visibility, at).Scan(&postID); err != nil {
			t.Fatal(err)
		}
		return postID
	}
	for i := 0; i < 14; i++ {
		post(fmt.Sprintf("📍 Quán %d\nNgon quá #AmThuc", i), "public", base.Add(time.Duration(i)*time.Minute))
	}
	post("📍 Quán khác\n#amthucviet", "public", base)
	post("📍 Quán bạn bè\n#amthuc", "friends", base)
	post("Không check-in #amthuc", "public", base)
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"local_food"}`, 200)
	food := func(count int, unlockedAt *time.Time) {
		t.Helper()
		// Identical reads from independently issued synthetic owner tokens.
		for i := 0; i < 2; i++ {
			var out travelPassport
			if err := json.Unmarshal(request("GET", "/api/feed/travel/passports/"+name, "", 200).Body.Bytes(), &out); err != nil {
				t.Fatal(err)
			}
			want := traveldomain.Badge{ID: "local_food", Rarity: "rare", XP: 250, Current: count, Target: 15, Unlocked: unlockedAt != nil, UnlockedAt: unlockedAt}
			b := badgeByID(t, out.BadgeProgress, "local_food")
			if b.UnlockedAt != nil {
				at := b.UnlockedAt.UTC()
				b.UnlockedAt = &at
			}
			if !reflect.DeepEqual(b, want) {
				t.Fatalf("food badge: got %+v, want %+v", b, want)
			}
			xp, pin := 0, ""
			if unlockedAt != nil {
				xp, pin = 250, "local_food"
			}
			if out.PinnedBadge != pin || out.Level == nil || out.Level.XP != xp {
				t.Fatalf("pin/XP: pin %q level %+v, want %q/%d", out.PinnedBadge, out.Level, pin, xp)
			}
		}
		var saved string
		if err := db.QueryRow(ctx, `SELECT pinned_badge FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&saved); err != nil || saved != "local_food" {
			t.Fatalf("stored pin changed: %q %v", saved, err)
		}
	}
	food(14, nil)
	fifteenthAt, sixteenthAt := base.Add(14*time.Minute), base.Add(15*time.Minute)
	const original = "📍 Bún chả\n#amthuc"
	fifteenth := post(original, "public", fifteenthAt)
	food(15, &fifteenthAt)
	sixteenth := post("📍 Bánh mì\n#amthuc", "public", sixteenthAt)
	food(15, &fifteenthAt)
	edit := func(postID int64, content string) {
		t.Helper()
		tag, err := db.Exec(ctx, `UPDATE posts SET content=$1 WHERE id=$2 AND user_id=$3`, content, postID, id)
		if err != nil || tag.RowsAffected() != 1 {
			t.Fatalf("edit fixture: %v %v", tag, err)
		}
	}
	// A tag edit shifts the derived unlock timestamp to the next qualifying
	// check-in. Removing the last qualifying tag hides rather than clears the pin.
	edit(fifteenth, "📍 Bún chả")
	food(15, &sixteenthAt)
	edit(sixteenth, "📍 Bánh mì")
	food(14, nil)
	edit(fifteenth, original)
	food(15, &fifteenthAt)
	var content string
	var created time.Time
	if err := db.QueryRow(ctx, `SELECT content,created_at FROM posts WHERE id=$1 AND user_id=$2`, fifteenth, id).Scan(&content, &created); err != nil || content != original || !created.Equal(fifteenthAt) {
		t.Fatalf("stored restored check-in: %q %v %v", content, created, err)
	}
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":""}`, 200)
	var cleared *string
	if err = db.QueryRow(ctx, `SELECT pinned_badge FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&cleared); err != nil || cleared != nil {
		t.Fatalf("pin not cleared: %v %v", cleared, err)
	}
}
