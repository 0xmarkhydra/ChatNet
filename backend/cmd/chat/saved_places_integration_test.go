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
}
