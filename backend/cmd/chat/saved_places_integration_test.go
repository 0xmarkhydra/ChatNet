package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Saved Places collections must not collide with the feed's saved place
// bookmarks, which use their own table and columns.
func TestSavedPlacesIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("local test database required")
	}
	ctx := context.Background()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	users := make([]int64, 2)
	tokens := make([]string, 2)
	for i := range users {
		name := fmt.Sprintf("saved_place_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Saved Place Test') RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], _ = authx.Sign("test", users[i], name, "Saved Place Test")
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/places/saved", authx.Middleware("test", http.HandlerFunc(s.listSavedPlaces)))
	mux.Handle("POST /api/places/saved", authx.Middleware("test", http.HandlerFunc(s.savePlace)))
	mux.Handle("DELETE /api/places/saved/{id}", authx.Middleware("test", http.HandlerFunc(s.deleteSavedPlace)))
	call := func(user int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != want {
			t.Fatalf("%s %s got %d want %d: %s", method, path, rec.Code, want, rec.Body.String())
		}
		return rec.Body.Bytes()
	}
	var created savedPlace
	json.Unmarshal(call(0, "POST", "/api/places/saved", `{"placeKey":"pho-thin","name":"Phở Thìn","category":"food","note":"Ăn sáng"}`, 201), &created)
	if created.ID == 0 || created.Name != "Phở Thìn" {
		t.Fatalf("unexpected saved place: %+v", created)
	}
	// Saving the same key again updates the entry instead of duplicating it.
	call(0, "POST", "/api/places/saved", `{"placeKey":"pho-thin","name":"Phở Thìn Lò Đúc","category":"food"}`, 201)
	var mine []savedPlace
	json.Unmarshal(call(0, "GET", "/api/places/saved?category=food", "", 200), &mine)
	if len(mine) != 1 || mine[0].Name != "Phở Thìn Lò Đúc" {
		t.Fatalf("unexpected list: %+v", mine)
	}
	var theirs []savedPlace
	json.Unmarshal(call(1, "GET", "/api/places/saved", "", 200), &theirs)
	if len(theirs) != 0 {
		t.Fatal("saved places leaked across accounts")
	}
	call(1, "DELETE", fmt.Sprintf("/api/places/saved/%d", created.ID), "", 404)
	call(0, "DELETE", fmt.Sprintf("/api/places/saved/%d", created.ID), "", 204)
	t.Run("collection_cap_and_category_filter", func(t *testing.T) {
		const base = "/api/places/saved"
		at := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
		rows, err := db.Query(ctx, `INSERT INTO saved_custom_places(user_id,place_key,name,category,created_at)
			SELECT $1,'cap-'||i,'Điểm '||i,CASE WHEN i<=3 THEN 'food' ELSE 'cafe' END,$2
			FROM generate_series(1,205) i RETURNING id,place_key,name,category,created_at`, users[0], at)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		var expected []savedPlace
		for rows.Next() {
			var v savedPlace
			if err := rows.Scan(&v.ID, &v.PlaceKey, &v.Name, &v.Category, &v.CreatedAt); err != nil {
				t.Fatal(err)
			}
			expected = append(expected, v)
		}
		if err := rows.Err(); err != nil || len(expected) != 205 {
			t.Fatal("fixture count", len(expected), err)
		}
		rows.Close()
		slices.SortFunc(expected, func(a, b savedPlace) int {
			if a.ID > b.ID {
				return -1
			}
			if a.ID < b.ID {
				return 1
			}
			return 0
		})
		check := func(filter string, want []savedPlace) {
			t.Helper()
			var got []savedPlace
			if err := json.Unmarshal(call(0, "GET", base+filter, "", 200), &got); err != nil || len(got) != len(want) {
				t.Fatalf("saved collection %s size=%d want=%d err=%v", filter, len(got), len(want), err)
			}
			for i, v := range got {
				w := want[i]
				if v.ID != w.ID || v.PlaceKey != w.PlaceKey || v.Name != w.Name || v.Category != w.Category || !v.CreatedAt.Equal(w.CreatedAt) {
					t.Fatalf("saved collection %s row %d differs", filter, i)
				}
			}
		}
		check("", expected[:200])
		var food, cafe []savedPlace
		for _, v := range expected {
			if v.Category == "food" {
				food = append(food, v)
			} else {
				cafe = append(cafe, v)
			}
		}
		if len(food) != 3 || len(cafe) != 202 {
			t.Fatal("fixture category counts")
		}
		check("?category=food", food)
		check("?category=cafe", cafe[:200])
		check("?category=hotel", nil)
		call(0, "GET", base+"?category=not-a-category", "", 400)
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM saved_custom_places WHERE user_id=$1", users[0]).Scan(&count); err != nil || count != 205 {
			t.Fatal("bounded read removed stored records", count, err)
		}
		oldest := expected[len(expected)-1]
		body := fmt.Sprintf(`{"placeKey":%q,"name":"Đổi phân loại","category":"hotel"}`, oldest.PlaceKey)
		var changed savedPlace
		if err := json.Unmarshal(call(0, "POST", base, body, 201), &changed); err != nil || changed.ID != oldest.ID || !changed.CreatedAt.Equal(oldest.CreatedAt) {
			t.Fatal("upsert of older item changed identity or creation time", err)
		}
		check("?category=hotel", []savedPlace{changed})
		check("", expected[:200])
		if err := db.QueryRow(ctx, "SELECT count(*) FROM saved_custom_places WHERE user_id=$1", users[0]).Scan(&count); err != nil || count != 205 {
			t.Fatal("older item update duplicated or deleted data", count, err)
		}
	})
}
