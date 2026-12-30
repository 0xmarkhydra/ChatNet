package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestContactSyncIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" {
		t.Fatal("contact sync test requires local test_d")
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
	var users [4]int64
	for i := range users {
		name := "sync_" + uuid.NewString()[:8]
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
	}
	owner, peer, other, stranger := users[0], users[1], users[2], users[3]
	for _, id := range []int64{peer, other} {
		exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status,created_at)
			VALUES(LEAST($1::bigint,$2),GREATEST($1::bigint,$2),$1,'accepted',NOW())`, owner, id)
	}
	token, err := authx.Sign("sync-test", owner, "viewer", "Viewer")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	handler := authx.Middleware("sync-test", http.HandlerFunc(s.listEntityContacts))
	t.Setenv("CHATNET_CONTACTS_ENTITY_PILOT", "1")
	call := func(query string, status int, etag string) (*httptest.ResponseRecorder, map[string]any) {
		t.Helper()
		r := httptest.NewRequest("GET", "/api/v1/entities/contacts?sync=1&"+query, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		r.Header.Set("If-None-Match", etag)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s: got %d want %d: %s", query, w.Code, status, w.Body.String())
		}
		var body map[string]any
		if w.Body.Len() > 0 && json.Unmarshal(w.Body.Bytes(), &body) != nil {
			t.Fatal(w.Body.String())
		}
		return w, body
	}
	revision := func(body map[string]any) int64 {
		return int64(body["meta"].(map[string]any)["revisions"].(map[string]any)["contact:all"].(float64))
	}
	first, page := call("limit=1", 200, "")
	initial := revision(page)
	meta := page["meta"].(map[string]any)
	cursor := meta["nextCursor"].(string)
	_, second := call("limit=1&cursor="+url.QueryEscape(cursor), 200, "")
	if revision(second) != initial {
		t.Fatal("page revision changed")
	}
	call("limit=1", 304, first.Header().Get("ETag"))
	exec(`INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname,note,favorite) VALUES($1,$2,'Alias','Private note',TRUE)`, owner, peer)
	call("limit=1&cursor="+url.QueryEscape(cursor), 400, "")
	_, delta := call("since="+strconv.FormatInt(initial, 10), 200, "")
	updated := revision(delta)
	if updated != initial+1 || !strings.Contains(fmt.Sprint(delta), "Private note") {
		t.Fatalf("invalid metadata delta: %v", delta)
	}
	if strings.Contains(fmt.Sprint(delta), "Private note") && strings.Contains(fmt.Sprint(delta), "password") {
		t.Fatal("private fields leaked")
	}
	marker := fmt.Sprintf(`{"type":"contact.changed","revision":%d}`, updated)
	frame, ok := s.renderRealtime(ctx, marker, &authx.Claims{UserID: owner})
	if !ok || !strings.Contains(frame, "Private note") {
		t.Fatalf("invalid live frame: %s", frame)
	}
	frame, ok = s.renderRealtime(ctx, marker, &authx.Claims{UserID: stranger})
	if !ok || strings.Contains(frame, "Private note") {
		t.Fatalf("cross-viewer disclosure: %s", frame)
	}
	exec(`UPDATE users SET display_name='Updated profile' WHERE id=$1`, peer)
	_, profile := call("since="+strconv.FormatInt(updated, 10), 200, "")
	if revision(profile) != updated+1 || !strings.Contains(fmt.Sprint(profile), "Updated profile") {
		t.Fatalf("invalid profile delta: %v", profile)
	}
	frame, ok = s.renderRealtime(ctx, marker, &authx.Claims{UserID: owner})
	if !ok || !strings.Contains(frame, "contacts.resync") || strings.Contains(frame, "Private note") {
		t.Fatalf("old frame must resync: %s", frame)
	}
	exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, peer, owner)
	_, blocked := call("since="+strconv.FormatInt(updated+1, 10), 200, "")
	if blocked["removed"] == nil || strings.Contains(fmt.Sprint(blocked["object"]), "Private note") {
		t.Fatalf("blocked data leaked: %v", blocked)
	}
	if !strings.Contains(fmt.Sprint(blocked["removed"]), strconv.FormatInt(peer, 10)) {
		t.Fatal("missing tombstone")
	}
	exec(`DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2`, peer, owner)
	_, restored := call("since="+strconv.FormatInt(updated+2, 10), 200, "")
	if restored["has"] == nil || !strings.Contains(fmt.Sprint(restored["object"]), "Private note") {
		t.Fatalf("missing restored contact: %v", restored)
	}
	call("since=999999999", 400, "")
	call("since=-1", 400, "")
	var count int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM realtime_outbox WHERE event_type='contact.changed'
		AND $1=ANY(recipients) AND contact_changes IS NOT NULL`, owner).Scan(&count); err != nil || count < 4 {
		t.Fatalf("missing outbox changes: %d %v", count, err)
	}
}
