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

func TestTravelCollectionVisibilityIntegration(t *testing.T) {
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
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "collection-scope-fixture"
	var ids [3]int64
	var names, tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("cv_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("actor %d %s %s=%d want %d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	id, item := uuid.NewString(), uuid.NewString()
	base := "/api/feed/travel/me/collections"
	own := base + "/" + id
	profile := "/api/feed/travel/passports/" + names[0] + "/collections"
	read := profile + "/" + id + "/items"
	check := func(actor int, path, mode string, count int64) {
		t.Helper()
		var p struct{ Collections []travelCollection }
		raw := req(actor, "GET", path, "", 200)
		if json.Unmarshal([]byte(raw), &p) != nil {
			t.Fatal(raw)
		}
		for _, c := range p.Collections {
			if c.ID == id && c.OwnerID == ids[0] {
				if c.Visibility != mode || c.PlaceCount != count || c.OwnerUsername != names[0] || c.Shared != (mode == "public") {
					t.Fatalf("metadata mismatch %+v", c)
				}
				return
			}
		}
		t.Fatal("collection missing", raw)
	}
	req(0, "PUT", own, `{"title":"Places","visibility":"private"}`, 200)
	req(0, "PUT", own+"/items/"+item, `{"placeId":"vn-01"}`, 204)
	req(1, "GET", read, "", 404)
	check(0, base, "private", 1)
	req(0, "PUT", own, `{"title":"Legacy","shared":true}`, 200)
	check(2, profile, "public", 1)
	req(2, "GET", read, "", 200)
	req(0, "PUT", own, `{"title":"Legacy private","shared":false}`, 200)
	req(2, "GET", read, "", 404)
	req(0, "PUT", own, `{"title":"Friends","visibility":"friends"}`, 200)
	req(1, "GET", read, "", 404)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[0], ids[1])
	check(1, base, "friends", 1)
	req(1, "GET", read, "", 200)
	req(2, "GET", read, "", 404)
	req(0, "PUT", own, `{"title":"Old client edit","shared":false}`, 200)
	check(1, profile, "friends", 1)
	exec("DELETE FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", ids[0], ids[1])
	req(1, "GET", read, "", 404)
	var group int64
	if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','collection fixture',$1) RETURNING id", ids[0]).Scan(&group); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", group, ids[0], ids[1])
	groupBody := fmt.Sprintf(`{"title":"Group","visibility":"group","groupId":%d}`, group)
	req(2, "PUT", base+"/"+uuid.NewString(), groupBody, 404)
	req(0, "PUT", own, groupBody, 200)
	check(1, base, "group", 1)
	req(1, "GET", read, "", 200)
	req(2, "GET", read, "", 404)
	req(2, "PUT", own+"/items/"+item, `{"placeId":"vn-01"}`, 404)
	req(2, "DELETE", own, "", 204)
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		req(1, "GET", read, "", 404)
		if strings.Contains(req(1, "GET", base, "", 200), id) {
			t.Fatal("blocked group collection leaked")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	req(1, "GET", read, "", 404)
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", group, ids[1])
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[0])
	req(1, "GET", read, "", 404)
	req(0, "GET", read, "", 200)
	exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", group, ids[0])
	exec("DELETE FROM conversations WHERE id=$1", group)
	req(1, "GET", read, "", 404)
	req(0, "GET", read, "", 200)
	req(0, "PUT", own, `{"title":"Private","visibility":"private"}`, 200)
	check(0, base, "private", 1)
	// Cross-owner duplicate client UUIDs must not alter another owner's collection or skip pagination.
	for i := 1; i <= 49; i++ {
		exec("INSERT INTO travel_collections(user_id,id,title) VALUES($1,$2::uuid,'cursor fixture')", ids[1], fmt.Sprintf("00000000-0000-0000-0000-%012d", i))
	}
	collision := "ffffffff-ffff-ffff-ffff-fffffffffff0"
	exec("INSERT INTO travel_collections(user_id,id,title,visibility_scope) VALUES($1,$3,'shared','friends'),($2,$3,'own',NULL)", ids[0], ids[1], collision)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[0], ids[1])
	var page struct {
		Collections []travelCollection
		NextCursor  *string
	}
	raw := req(1, "GET", base, "", 200)
	if json.Unmarshal([]byte(raw), &page) != nil || len(page.Collections) != 50 || page.NextCursor == nil || page.Collections[49].ID != collision || page.Collections[49].OwnerID != ids[0] {
		t.Fatal("first page", raw)
	}
	raw = req(1, "GET", base+"?after="+*page.NextCursor, "", 200)
	if json.Unmarshal([]byte(raw), &page) != nil || len(page.Collections) != 1 || page.Collections[0].ID != collision || page.Collections[0].OwnerID != ids[1] || page.NextCursor != nil {
		t.Fatal("second page", raw)
	}
}
