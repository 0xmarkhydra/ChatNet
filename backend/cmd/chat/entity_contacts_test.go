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
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestEntityContactsIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" {
		t.Fatal("contacts test requires local test_d")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	var ids [5]int64
	for i := range ids {
		name := "contacts_" + uuid.NewString()[:8]
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	for _, peer := range []int{0, 2, 3} {
		low, high := orderedUserPair(ids[1], ids[peer])
		exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status,created_at)
			VALUES($1,$2,$1,'accepted','2026-01-01T00:00:00Z')`, low, high)
	}
	token, err := authx.Sign("contacts-test", ids[1], "viewer", "Viewer")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	handler := httpx.RequestID(authx.Middleware("contacts-test", http.HandlerFunc(s.listEntityContacts)))
	call := func(path, etag string, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, "/api/v1/entities/contacts"+path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		r.Header.Set("If-None-Match", etag)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s: got %d want %d: %s", path, w.Code, status, w.Body.String())
		}
		return w
	}
	t.Setenv("CHATNET_CONTACTS_ENTITY_PILOT", "0")
	call("", "", 404)
	t.Setenv("CHATNET_CONTACTS_ENTITY_PILOT", "1")
	first := call("?limit=2", "", 200)
	var page struct {
		Has  map[string][]int64 `json:"has"`
		Meta struct {
			HasMore    bool   `json:"hasMore"`
			NextCursor string `json:"nextCursor"`
		} `json:"meta"`
	}
	if err := json.Unmarshal(first.Body.Bytes(), &page); err != nil || !page.Meta.HasMore || len(page.Has["contact:all"]) != 2 {
		t.Fatalf("invalid first page: %s %v", first.Body.String(), err)
	}
	call("?limit=2", first.Header().Get("ETag"), 304)
	low, high := orderedUserPair(ids[1], ids[4])
	exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status,created_at)
		VALUES($1,$2,$1,'accepted','2026-02-01T00:00:00Z')`, low, high)
	low, high = orderedUserPair(ids[1], ids[3])
	exec(`DELETE FROM friend_connections WHERE user_low=$1 AND user_high=$2`, low, high)
	second := call("?limit=2&cursor="+url.QueryEscape(page.Meta.NextCursor), "", 200)
	var tail struct {
		Changes map[string]struct {
			Append []int64 `json:"append"`
		} `json:"changes"`
	}
	if err := json.Unmarshal(second.Body.Bytes(), &tail); err != nil || len(tail.Changes["contact:all"].Append) != 1 {
		t.Fatalf("invalid second page: %s %v", second.Body.String(), err)
	}
	seen := map[int64]bool{}
	for _, id := range append(page.Has["contact:all"], tail.Changes["contact:all"].Append...) {
		if seen[id] {
			t.Fatal("duplicate contact across pages")
		}
		seen[id] = true
	}
	if seen[ids[4]] {
		t.Fatal("newer contact appeared in the next page")
	}
	exec(`DELETE FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)`, ids[1], ids[4])
	exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status,created_at)
		VALUES($1,$2,$1,'accepted','2026-01-01T00:00:00Z')`, low, high)
	call("?cursor=bad", "", 400)
	exec(`INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname) VALUES($1,$2,'Alias')`, ids[1], ids[3])
	updated := call("?limit=2", first.Header().Get("ETag"), 200)
	if !strings.Contains(updated.Body.String(), "Alias") {
		t.Fatal("metadata missing")
	}
	exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[3], ids[1])
	blocked := call("?limit=2", updated.Header().Get("ETag"), 200)
	if strings.Contains(blocked.Body.String(), "Alias") {
		t.Fatal("blocked contact disclosed")
	}
	// Both halves of the keyset have a matching index.
	for _, side := range []struct{ owner, peer, index string }{
		{"user_low", "user_high", "idx_friend_connections_low_page"},
		{"user_high", "user_low", "idx_friend_connections_high_page"},
	} {
		tx, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = tx.Exec(ctx, "SET LOCAL enable_seqscan=off"); err != nil {
			t.Fatal(err)
		}
		rows, err := tx.Query(ctx, fmt.Sprintf(`EXPLAIN (COSTS OFF) SELECT %s,created_at FROM friend_connections WHERE %s=$1 AND status='accepted'
			AND (created_at,%s)<(NOW(),999999) ORDER BY created_at DESC,%s DESC LIMIT 26`, side.peer, side.owner, side.peer, side.peer), ids[1])
		if err != nil {
			t.Fatal(err)
		}
		var plan strings.Builder
		for rows.Next() {
			var line string
			if err := rows.Scan(&line); err != nil {
				t.Fatal(err)
			}
			plan.WriteString(line)
		}
		rows.Close()
		_ = tx.Rollback(ctx)
		if !strings.Contains(plan.String(), side.index) {
			t.Fatalf("missing %s in plan: %s", side.index, plan.String())
		}
	}
}
