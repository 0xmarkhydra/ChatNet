package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"sort"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelCollectionScopedPageIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "collection-page-test"
	var ids [8]int64
	var names [8]string
	for i := range ids {
		names[i] = fmt.Sprintf("collection_page_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	}
	viewer := ids[1]
	sid := uuid.NewString()
	exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", names[1]+"-fixture", viewer, sid)
	token, e := authx.Sign(secret, viewer, names[1], names[1], sid)
	if e != nil {
		t.Fatal(e)
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		owned := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", viewer, sid)}
		for bucket := firstBucket; bucket <= end; bucket++ {
			owned = append(owned, fmt.Sprintf("chatnet:rate:feed:travel-collections:%d:%d", bucket, viewer))
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("collection page fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("collection page fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("collection page fixture keys remain", err)
		}
	}()
	for _, i := range []int{0, 2, 3, 6, 7} {
		status := "accepted"
		if i == 3 {
			status = "pending"
		}
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,$3)", viewer, ids[i], status)
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", viewer, ids[6], ids[7])
	var group, direct int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", viewer).Scan(&group); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,created_by) VALUES('direct',$1) RETURNING id", viewer).Scan(&direct); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	for _, i := range []int{0, 1, 5, 6, 7} {
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", group, ids[i])
	}
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", direct, viewer, ids[4])
	var post int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content) VALUES($1,'fixture') RETURNING id", viewer).Scan(&post); e != nil {
		t.Fatal(e)
	}
	// Explicit expected visible sets. Shared legacy public collections of other
	// users are not part of this endpoint; the owner's orphaned group is.
	var own, lowFriend, highFriend, groupRows, lowGroup []travelCollection
	add := func(actor, num int, mode string, g *int64, expected *[]travelCollection) {
		t.Helper()
		id := fmt.Sprintf("00000000-0000-0000-0000-%012d", num)
		title := fmt.Sprintf("fixture %d/%d", actor, num)
		var scope *string
		shared := mode == "public"
		if mode != "public" && mode != "legacy-private" {
			scope = &mode
		}
		exec("INSERT INTO travel_collections(user_id,id,title,shared,visibility_scope,shared_group_id) VALUES($1,$2,$3,$4,$5,$6)", ids[actor], id, title, shared, scope, g)
		var count int64
		if num%5 == 0 {
			exec("INSERT INTO travel_collection_items(user_id,collection_id,id,place_id) VALUES($1,$2,$3,'vn-01')", ids[actor], id, uuid.NewString())
			count = 1
			exec("INSERT INTO travel_collection_items(user_id,collection_id,id,post_id) VALUES($1,$2,$3,$4)", ids[actor], id, uuid.NewString(), post)
		}
		if expected != nil {
			if mode == "legacy-private" {
				mode = "private"
			}
			*expected = append(*expected, travelCollection{ID: id, Title: title, Shared: shared, Visibility: mode, GroupID: g, PlaceCount: count, OwnerID: ids[actor], OwnerUsername: names[actor]})
		}
	}
	for n := 1; n <= 70; n++ {
		add(1, n, "legacy-private", nil, &own)
		add(0, n, "friends", nil, &lowFriend)
		add(5, n, "group", &group, &groupRows)
	}
	add(2, 1, "friends", nil, &highFriend)
	add(0, 71, "group", &group, &lowGroup)
	add(1, 71, "public", nil, &own)
	add(1, 72, "group", nil, &own)
	add(0, 72, "public", nil, nil)
	add(2, 2, "private", nil, nil)
	add(3, 1, "friends", nil, nil)
	add(4, 1, "group", &group, nil)
	add(4, 2, "group", &direct, nil)
	add(6, 1, "friends", nil, nil)
	add(6, 2, "group", &group, nil)
	add(7, 1, "friends", nil, nil)
	add(7, 2, "group", &group, nil)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	path := "/api/feed/travel/me/collections"
	request := func(after string, expect int) *httptest.ResponseRecorder {
		t.Helper()
		u := path
		if after != "" {
			u += "?after=" + url.QueryEscape(after)
		}
		r := httptest.NewRequest("GET", u, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != expect || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("status=%d want=%d cache=%s", w.Code, expect, w.Header().Get("Cache-Control"))
		}
		return w
	}
	assertPages := func(groups ...[]travelCollection) {
		t.Helper()
		want := []travelCollection{}
		for _, g := range groups {
			want = append(want, g...)
		}
		sort.Slice(want, func(i, j int) bool {
			if want[i].ID == want[j].ID {
				return want[i].OwnerID < want[j].OwnerID
			}
			return want[i].ID < want[j].ID
		})
		after := ""
		for offset := 0; ; {
			var p struct {
				Collections []travelCollection
				NextCursor  *string
			}
			w := request(after, 200)
			if e := json.Unmarshal(w.Body.Bytes(), &p); e != nil {
				t.Fatal(e)
			}
			end := min(offset+50, len(want))
			expected := want[offset:end]
			gotJSON, _ := json.Marshal(p.Collections)
			wantJSON, _ := json.Marshal(expected)
			if string(gotJSON) != string(wantJSON) {
				t.Fatalf("page starting %d differs: got %d want %d", offset, len(p.Collections), len(expected))
			}
			if end == len(want) {
				if p.NextCursor != nil {
					t.Fatal("unexpected next cursor")
				}
				break
			}
			last := want[end-1]
			next := fmt.Sprintf("%s:%d", last.ID, last.OwnerID)
			if p.NextCursor == nil || *p.NextCursor != next {
				t.Fatal("composite cursor mismatch")
			}
			after = next
			offset = end
		}
	}
	assertPages(own, lowFriend, highFriend, groupRows, lowGroup)
	// Revoked group membership on the owner side and accepted friendship changed.
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[5])
	exec("UPDATE friend_connections SET status='pending' WHERE user_low=$1 AND user_high=$2", ids[0], viewer)
	assertPages(own, highFriend, lowGroup)
	// Viewer no longer in group: even a friend cannot see group-scoped data.
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, viewer)
	assertPages(own, highFriend)
	request("00000000-0000-0000-0000-000000000000:1", 400)
	request("bad", 400)
}
