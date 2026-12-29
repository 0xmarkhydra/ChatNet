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
	cfg, e := disposableFeedReactionDBConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	db, e := pgxpool.NewWithConfig(ctx, cfg)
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
	const secret = "collection-scope-fixture"
	var ids [3]int64
	var names [3]string
	var tokens [4]string
	var sessionKeys []string
	startBucket := time.Now().Unix() / 60
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, uid := range ids {
				if uid == 0 {
					continue
				}
				for _, scope := range []string{"travel-collection-write", "travel-collection-item-write", "travel-collections", "travel-collection-items"} {
					sessionKeys = append(sessionKeys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		if len(sessionKeys) > 0 {
			if e := rdb.Del(cleanup, sessionKeys...).Err(); e != nil {
				t.Error(e)
			}
		}
	}()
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
		device := func(index int, suffix string) {
			t.Helper()
			sid := uuid.NewString()
			keys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
			if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
				t.Fatalf("session fixture key collision %d: %v", n, e)
			}
			sessionKeys = append(sessionKeys, keys...)
			exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+suffix, ids[i], sid)
			tokens[index], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
			if e != nil {
				t.Fatal(e)
			}
		}
		device(i, "-fixture")
		if i == 0 {
			device(3, "-second-fixture")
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
	subs := make([]*redis.PubSub, len(ids))
	for i, id := range ids {
		subs[i] = rdb.Subscribe(ctx, authx.UserChannel(id))
		defer subs[i].Close()
		if _, e := subs[i].Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	checkEvents := func(want int) {
		t.Helper()
		for i, sub := range subs {
			marker := "collection-fixture-" + uuid.NewString()
			deadline, done := context.WithTimeout(ctx, 3*time.Second)
			if n, e := rdb.Publish(deadline, authx.UserChannel(ids[i]), marker).Result(); e != nil || n != 1 {
				done()
				t.Fatalf("collection marker subscribers=%d: %v", n, e)
			}
			seen := 0
			for {
				msg, e := sub.ReceiveMessage(deadline)
				if e != nil {
					done()
					t.Fatal(e)
				}
				if msg.Payload == marker {
					break
				}
				var evt struct {
					Type, TravelScope string
					ConversationID    int64
				}
				if json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.Type != "travel.updated" || evt.TravelScope != travelScopeResources || evt.ConversationID != 0 || i != 0 {
					done()
					t.Fatal("unexpected collection invalidation", i)
				}
				seen++
			}
			done()
			n := want
			if i != 0 {
				n = 0
			}
			if want >= 0 && seen != n {
				t.Fatalf("collection events actor %d got %d want %d", i, seen, n)
			}
		}
	}
	snapshot := func(user int64) string {
		t.Helper()
		var rows string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'collection',(SELECT to_jsonb(c) FROM travel_collections c WHERE c.user_id=$1 AND c.id=$2),
 'items',(SELECT jsonb_agg(to_jsonb(i) ORDER BY i.id) FROM travel_collection_items i WHERE i.user_id=$1 AND i.collection_id=$2))::text`, user, id).Scan(&rows); e != nil {
			t.Fatal(e)
		}
		return rows
	}
	views := func(member, visitor bool) []string {
		t.Helper()
		var result []string
		for _, actor := range []int{0, 3, 1, 2} {
			status := 404
			if actor == 0 || actor == 3 || actor == 1 && member || actor == 2 && visitor {
				status = 200
			}
			result = append(result, req(actor, "GET", profile, "", 200), req(actor, "GET", read, "", status))
		}
		return result
	}
	fault := func(table, event, predicate string, member, visitor bool, attempt func()) {
		t.Helper()
		before, foreign, beforeViews := snapshot(ids[0]), snapshot(ids[2]), views(member, visitor)
		ident := fmt.Sprintf("collection_commit_fixture_%d", ids[0])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture collection commit fault'; END $$")
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON "+table); e != nil {
				t.Error(e)
			}
		}()
		attempt()
		if snapshot(ids[0]) != before || snapshot(ids[2]) != foreign || !slices.Equal(views(member, visitor), beforeViews) {
			t.Fatal("collection commit failure changed durable state or audience views")
		}
		checkEvents(0)
	}
	updatePredicate := fmt.Sprintf("NEW.user_id=%d AND NEW.id='%s'::uuid", ids[0], id)
	fault("travel_collections", "UPDATE", updatePredicate, false, false, func() {
		req(0, "PUT", own, `{"title":"Legacy","shared":true}`, 503)
	})
	req(3, "PUT", own, `{"title":"Legacy","shared":true}`, 200)
	checkEvents(1)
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
	checkEvents(-1) // Prior successful owner edits have been checked by the original assertions.
	fault("travel_collections", "UPDATE", updatePredicate, true, false, func() {
		req(0, "PUT", own, `{"title":"Private","visibility":"private"}`, 503)
	})
	req(3, "PUT", own, `{"title":"Private","visibility":"private"}`, 200)
	checkEvents(1)
	check(0, base, "private", 1)
	req(1, "GET", read, "", 404)
	req(0, "PUT", own, groupBody, 200)
	checkEvents(1)
	check(1, base, "group", 1)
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
	// A client-generated matching UUID owned by another user must survive
	// both a failed cascade and a successful delete of the owner's collection.
	checkEvents(-1)
	exec("INSERT INTO travel_collections(user_id,id,title) VALUES($1,$2::uuid,'foreign fixture')", ids[2], id)
	exec("INSERT INTO travel_collection_items(user_id,collection_id,id,place_id) VALUES($1,$2::uuid,$3::uuid,'vn-01')", ids[2], id, item)
	foreignBefore := snapshot(ids[2])
	foreignRead := "/api/feed/travel/passports/" + names[2] + "/collections/" + id + "/items"
	foreignView := req(2, "GET", foreignRead, "", 200)
	deleteItem := own + "/items/" + item
	fault("travel_collection_items", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.collection_id='%s'::uuid AND OLD.id='%s'::uuid", ids[0], id, item), false, false, func() {
		req(0, "DELETE", deleteItem, "", 503)
	})
	req(3, "DELETE", deleteItem, "", 204)
	checkEvents(1)
	check(0, base, "private", 0)
	if snapshot(ids[2]) != foreignBefore || req(2, "GET", foreignRead, "", 200) != foreignView {
		t.Fatal("item delete crossed owner boundary")
	}
	req(0, "PUT", deleteItem, `{"placeId":"vn-01"}`, 204)
	checkEvents(1)
	check(0, base, "private", 1)
	fault("travel_collections", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.id='%s'::uuid", ids[0], id), false, false, func() {
		req(0, "DELETE", own, "", 503)
	})
	req(3, "DELETE", own, "", 204)
	checkEvents(1)
	for _, actor := range []int{0, 3, 1, 2} {
		req(actor, "GET", read, "", 404)
	}
	var remaining int
	if e := db.QueryRow(ctx, "SELECT (SELECT count(*) FROM travel_collections WHERE user_id=$1 AND id=$2)+(SELECT count(*) FROM travel_collection_items WHERE user_id=$1 AND collection_id=$2)", ids[0], id).Scan(&remaining); e != nil || remaining != 0 {
		t.Fatalf("owner cascade remaining=%d %v", remaining, e)
	}
	if snapshot(ids[2]) != foreignBefore || req(2, "GET", foreignRead, "", 200) != foreignView {
		t.Fatal("collection delete crossed owner boundary")
	}
	req(0, "DELETE", own, "", 204)
	checkEvents(0)

}
