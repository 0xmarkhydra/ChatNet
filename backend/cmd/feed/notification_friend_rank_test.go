package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestNotificationCenterLatestFriendEventRankIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	prefix := fmt.Sprintf("rank_notice_%d", time.Now().UnixNano())
	var ids [3]int64
	defer func() {
		if _, err := db.Exec(context.Background(), `DELETE FROM users WHERE id=ANY($1::bigint[])`, ids[:]); err != nil {
			t.Error(err)
		}
	}()
	for i := range ids {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$2,'pending'),($1,$3,$3,'pending')`, ids[0], ids[1], ids[2]); err != nil {
		t.Fatal(err)
	}
	at := time.Date(2026, 12, 25, 0, 0, 0, 0, time.UTC)
	var notices [4]int64
	for i := range notices {
		sender := ids[1]
		if i == 2 {
			sender = ids[2]
		}
		var readAt *time.Time
		if i == 3 {
			readAt = &at
		}
		if err := db.QueryRow(ctx, `INSERT INTO friend_request_events(sender_id,recipient_id,created_at,read_at) VALUES($1,$2,$3,$4) RETURNING id`, sender, ids[0], at, readAt).Scan(&notices[i]); err != nil {
			t.Fatal(err)
		}
	}
	token, err := authx.Sign("fixture-only", ids[0], prefix+"_0", "viewer")
	if err != nil {
		t.Fatal(err)
	}
	h := authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db}).notificationCenter))
	type item struct {
		ID     int64  `json:"id"`
		Status string `json:"friendStatus"`
	}
	type result struct {
		Items  []item           `json:"items"`
		Next   *string          `json:"nextCursor"`
		Unread map[string]int64 `json:"unreadCounts"`
	}
	list := func(query string) result {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, "/api/feed/notifications?"+query, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var got result
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil {
			t.Fatalf("status=%d result=%s", w.Code, w.Body.String())
		}
		return got
	}
	a := list("limit=1")
	if len(a.Items) != 1 || a.Items[0] != (item{notices[3], "pending"}) || a.Next == nil || a.Unread["friends"] != 3 {
		t.Fatalf("first page %+v", a)
	}
	b := list("limit=10&cursor=" + url.QueryEscape(*a.Next))
	if len(b.Items) != 3 || b.Items[0] != (item{notices[2], "pending"}) || b.Items[1] != (item{notices[1], "processed"}) || b.Items[2] != (item{notices[0], "processed"}) {
		t.Fatalf("cursor page %+v", b)
	}
	c := list("filter=unread")
	if len(c.Items) != 3 || c.Items[0] != (item{notices[2], "pending"}) || c.Items[1] != (item{notices[1], "processed"}) || c.Items[2] != (item{notices[0], "processed"}) || c.Unread["all"] != 3 {
		t.Fatalf("unread projection %+v", c)
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[1], ids[0]); err != nil {
		t.Fatal(err)
	}
	d := list("filter=friends")
	if len(d.Items) != 1 || d.Items[0] != (item{notices[2], "pending"}) || d.Unread["all"] != 1 {
		t.Fatalf("blocked projection %+v", d)
	}
	empty := list("filter=travel")
	if len(empty.Items) != 0 || empty.Unread["all"] != 1 || empty.Unread["friends"] != 1 || empty.Unread["travel"] != 0 {
		t.Fatalf("empty result loses counts %+v", empty)
	}
}
