package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestValidPlaceCategory(t *testing.T) {
	for _, cat := range []string{"food", "cafe", "hotel", "attraction", "shop", "other"} {
		if !validPlaceCategory(cat) {
			t.Errorf("expected category %q to be valid", cat)
		}
	}
	for _, cat := range []string{"", "invalid", "restaurant"} {
		if validPlaceCategory(cat) {
			t.Errorf("expected category %q to be invalid", cat)
		}
	}
}

func TestChatSavedPlacesIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "saved-place-fixture"
	var ids [2]int64
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("sp_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		if _, e = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid); e != nil {
			t.Fatal(e)
		}
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerSavedPlaces(mux)
	const base = "/api/places/saved"
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	get := req(0, "GET", base, "")
	post := req(0, "POST", base, `{"placeKey":"fixture","name":"Fixture cafe","category":"cafe","address":"Fixture road","note":"fixture","lat":12.3,"lng":45.6}`)
	if get.Code != 200 || post.Code != 201 {
		del := req(0, "DELETE", base+"/1", "")
		// On the old schema, the API intentionally hides SQL internals. Capture
		// the exact database error in this isolated fixture for the regression.
		var id int64
		err := db.QueryRow(ctx, "SELECT id FROM saved_places LIMIT 1").Scan(&id)
		t.Fatalf("saved place GET=%d POST=%d DELETE=%d; legacy schema query: %v", get.Code, post.Code, del.Code, err)
	}
	var p savedPlace
	if e = json.Unmarshal(post.Body.Bytes(), &p); e != nil || p.ID <= 0 || p.Name != "Fixture cafe" || p.Lat == nil || *p.Lat != 12.3 {
		t.Fatal("saved place result", e)
	}
	var items []savedPlace
	if e = json.Unmarshal(call(0, "GET", base+"?category=cafe", "", 200), &items); e != nil || len(items) != 1 || items[0].ID != p.ID {
		t.Fatal("saved place list", e)
	}
	if e = json.Unmarshal(call(1, "GET", base, "", 200), &items); e != nil || len(items) != 0 {
		t.Fatal("saved places leaked")
	}
	raw := call(0, "POST", base, `{"placeKey":"fixture","name":"Updated fixture","category":"food"}`, 201)
	var updated savedPlace
	if e = json.Unmarshal(raw, &updated); e != nil || updated.ID != p.ID || updated.Name != "Updated fixture" {
		t.Fatal("saved place must upsert", e)
	}
	delPath := fmt.Sprintf("%s/%d", base, p.ID)
	call(1, "DELETE", delPath, "", 404)
	call(0, "DELETE", delPath, "", 204)
	call(0, "DELETE", delPath, "", 404)
	if e = json.Unmarshal(call(0, "GET", base, "", 200), &items); e != nil || len(items) != 0 {
		t.Fatal("delete failed")
	}
}
