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
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestNotificationCenterIntegration(t *testing.T) {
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
	for range 2 {
		if e = database.Migrate(ctx, db); e != nil {
			t.Fatal(e)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	var ids [4]int64
	var tokens [4]string
	for i := range ids {
		name := fmt.Sprintf("center_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign("notification-center-fixture", ids[i], name, name)
		if e != nil {
			t.Fatal(e)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$2,'pending'),($1,$3,$1,'accepted'),($2,$3,$2,'accepted')", ids[0], ids[1], ids[2])
	var post, notice int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'fixture','public') RETURNING id", ids[1]).Scan(&post); e != nil {
		t.Fatal(e)
	}
	notice = 1_000_000_000_000 + time.Now().UnixNano()%1_000_000_000
	exec("INSERT INTO post_mentions(id,post_id,user_id,created_at) VALUES($1,$2,$3,NOW()-INTERVAL '1 minute')", notice, post, ids[0])
	exec("INSERT INTO friend_request_events(id,sender_id,recipient_id,created_at) VALUES($1,$2,$3,NOW())", notice, ids[1], ids[0])
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'fixture','fixture','2026-12-24','2026-12-25')", ids[1], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id) VALUES($1,$2::uuid,$3)", ids[1], trip, ids[0])
	exec("INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind,created_at) VALUES($1,$2::uuid,$3,$1,'travel_invite',NOW()-INTERVAL '2 minutes')", ids[1], trip, ids[0])
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"GET /api/feed/notifications": s.notificationCenter, "POST /api/feed/notifications/read-all": s.readNotificationCenter, "POST /api/feed/notifications/{source}/{id}/read": s.readNotificationCenter, "GET /api/feed/mentions": s.listPostMentions} {
		mux.Handle(pattern, authx.Middleware("notification-center-fixture", h))
	}
	const path = "/api/feed/notifications"
	call := func(actor int, method, p string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, p, strings.NewReader("")).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, p, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	type item struct {
		ID                   int64
		Source, FriendStatus string
		MutualFriendsCount   *int64
		ReadAt               *time.Time
		PostID, SenderID     int64
	}
	type page struct {
		Items        []item
		NextCursor   *string
		UnreadCounts map[string]int64
	}
	list := func(actor int, q string) page {
		t.Helper()
		var v page
		if e = json.Unmarshal(call(actor, "GET", path+q, 200), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	first := list(0, "?limit=1")
	if len(first.Items) != 1 || first.Items[0].Source != "friend" || first.Items[0].ID != notice || first.Items[0].FriendStatus != "pending" || first.Items[0].MutualFriendsCount == nil || *first.Items[0].MutualFriendsCount != 1 || first.NextCursor == nil || first.UnreadCounts["all"] != 3 || first.UnreadCounts["friends"] != 1 || first.UnreadCounts["travel"] != 1 {
		t.Fatal(first)
	}
	// A newer event must not shift page boundaries; it has a different source and ID.
	exec("INSERT INTO friend_request_events(sender_id,recipient_id,created_at) VALUES($1,$2,NOW()+INTERVAL '1 minute')", ids[3], ids[0])
	next := list(0, "?limit=10&cursor="+*first.NextCursor)
	if len(next.Items) != 2 || next.Items[0].Source != "mention" || next.Items[0].ID != notice || next.Items[0].PostID != post || next.Items[1].Source != "travel" {
		t.Fatal(next)
	}
	read := fmt.Sprintf("%s/friend/%d/read", path, notice)
	call(3, "POST", read, 404)
	call(0, "POST", read, 204)
	unread := list(0, "?filter=unread")
	if unread.UnreadCounts["all"] != 3 || unread.UnreadCounts["friends"] != 1 || len(unread.Items) != 3 {
		t.Fatal(unread)
	}
	call(0, "POST", path+"/read-all?filter=friends", 204)
	if v := list(0, "?filter=friends"); len(v.Items) != 2 || v.UnreadCounts["all"] != 2 || v.UnreadCounts["friends"] != 0 {
		t.Fatal(v)
	}
	call(0, "POST", path+"/read-all?filter=travel", 204)
	if v := list(0, "?filter=travel"); len(v.Items) != 1 || v.UnreadCounts["travel"] != 0 || v.UnreadCounts["all"] != 1 {
		t.Fatal(v)
	}
	// A processed invitation must no longer be actionable.
	exec("UPDATE friend_connections SET status='accepted' WHERE user_low=$1 AND user_high=$2", ids[0], ids[1])
	if v := list(0, "?filter=friends"); v.Items[1].FriendStatus != "accepted" {
		t.Fatal(v)
	}
	exec("DELETE FROM posts WHERE id=$1", post)
	if v := list(0, ""); v.UnreadCounts["all"] != 0 || len(v.Items) != 3 {
		t.Fatal(v)
	}
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if v := list(0, ""); len(v.Items) != 1 || v.Items[0].SenderID != ids[3] {
			t.Fatal(v)
		}
		call(0, "POST", read, 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	if v := list(1, ""); len(v.Items) != 0 {
		t.Fatal("cross-account leak", v)
	}
	call(0, "GET", path+"?cursor=bad", 400)
	call(0, "GET", path+"?limit=101", 400)
	call(0, "GET", path+"?filter=wrong", 400)
	call(0, "GET", "/api/feed/mentions", 200)
}

func TestNotificationCursorRoundTrip(t *testing.T) {
	v := notificationCursor{CreatedAt: time.Now().UTC(), Source: "friend", ID: 42}
	got, e := decodeNotificationCursor(encodeNotificationCursor(v))
	if e != nil || got != v {
		t.Fatal(got, e)
	}
	for _, v := range []notificationCursor{{Source: "friend", ID: 42}, {CreatedAt: time.Now(), Source: "unknown", ID: 42}, {CreatedAt: time.Now(), Source: "friend", ID: 0}} {
		if _, e = decodeNotificationCursor(encodeNotificationCursor(v)); e == nil {
			t.Fatal("accepted invalid cursor", v)
		}
	}
}
