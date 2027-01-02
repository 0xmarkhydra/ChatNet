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
	"slices"
	"strings"
	"testing"
	"time"
)

func TestTravelPackingIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e := rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "packing-fixture"
	var ids [3]int64
	var names, tokens, sessions [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("packing_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := firstBucket; bucket <= end; bucket++ {
				owned = append(owned, fmt.Sprintf("chatnet:rate:feed:travel-packing-write:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("packing fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("packing fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("packing fixture keys remain", err)
		}
	}()
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'packing fixture','fixture','2026-12-24','2026-12-25')", ids[0], trip)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE),($1,$2::uuid,$4,FALSE)", ids[0], trip, ids[1], ids[2])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPacking(mux)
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
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	owner := "/api/feed/travel/me/trips/" + trip + "/packing"
	member := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/packing"
	list := func(actor int, path string) packingList {
		t.Helper()
		var v packingList
		if e := json.Unmarshal(call(actor, "GET", path, "", 200), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	checkCounts := func(payload []byte, packed, total int) {
		t.Helper()
		var got struct {
			PackedCount *int `json:"packedCount"`
			TotalCount  *int `json:"totalCount"`
		}
		if err := json.Unmarshal(payload, &got); err != nil {
			t.Fatal(err)
		}
		if got.PackedCount == nil || got.TotalCount == nil || *got.PackedCount != packed || *got.TotalCount != total {
			t.Fatalf("expected counts %d/%d in %s", packed, total, payload)
		}
	}
	a, b := uuid.NewString(), uuid.NewString()
	checkCounts(call(0, "DELETE", owner+"/"+a, "", 200), 0, 0)
	checkCounts(call(0, "PUT", owner+"/"+a, `{"name":"Fixture A","packed":true}`, 200), 1, 1)
	checkCounts(call(0, "PUT", owner+"/"+a, `{"name":"Fixture A","packed":true}`, 200), 1, 1)
	checkCounts(call(0, "PUT", owner+"/"+b, `{"name":"Fixture B"}`, 200), 1, 2)
	if v := list(0, owner); v.TotalCount != 2 || v.PackedCount != 1 || v.Items[0].ID != a {
		t.Fatalf("bad owner list %+v", v)
	}
	if v := list(1, member); v.TotalCount != 0 {
		t.Fatal("packing leaked to member")
	}
	call(2, "GET", member, "", 404)
	call(1, "PUT", member+"/"+a, `{"packed":false}`, 400)
	call(1, "PUT", member+"/"+a, `{"name":"Personal item"}`, 200)
	if v := list(0, owner); v.Items[0].Name != "Fixture A" || !v.Items[0].Packed {
		t.Fatal("member changed owner item")
	}
	call(0, "PUT", owner+"/order", fmt.Sprintf(`{"itemIds":[%q,%q]}`, b, a), 200)
	if v := list(0, owner); v.Items[0].ID != b || v.Items[0].Position != 0 || v.Items[1].Position != 1 {
		t.Fatal("order not saved")
	}
	call(0, "PUT", owner+"/order", fmt.Sprintf(`{"itemIds":[%q,%q]}`, a, a), 400)
	call(0, "PUT", owner+"/order", fmt.Sprintf(`{"itemIds":[%q]}`, a), 409)
	checkCounts(call(0, "PUT", owner+"/"+b, `{"packed":true,"name":"Edited"}`, 200), 2, 2)
	if v := list(0, owner); v.PackedCount != 2 || v.Items[0].Name != "Edited" {
		t.Fatal("edit failed")
	}
	checkCounts(call(0, "DELETE", owner+"/"+b, "", 200), 1, 1)
	checkCounts(call(0, "DELETE", owner+"/"+b, "", 200), 1, 1)
	exec("INSERT INTO travel_packing_items(trip_owner_id,trip_id,user_id,id,name,position) SELECT $1,$2::uuid,$1,gen_random_uuid(),'fixture',n FROM generate_series(2,199) n", ids[0], trip)
	start := make(chan struct{})
	results := make(chan int, 2)
	for range 2 {
		go func() { <-start; results <- req(0, "PUT", owner+"/"+uuid.NewString(), `{"name":"Last item"}`).Code }()
	}
	close(start)
	x, y := <-results, <-results
	if x == 409 {
		x, y = y, x
	}
	if x != 200 || y != 409 {
		t.Fatalf("cap race %d %d", x, y)
	}
	if v := list(0, owner); v.TotalCount != 200 {
		t.Fatal("capacity wrong", v.TotalCount)
	}
	checkCounts(call(0, "PUT", owner+"/"+a, `{"packed":false}`, 200), 0, 200)
	if v := list(0, owner); v.TotalCount != 200 || v.PackedCount != 0 {
		t.Fatal("update at capacity failed")
	}
	// Reorder a full list twice and verify every item, including its metadata
	// and contiguous position, in the write response and subsequent read.
	call(0, "PUT", owner+"/"+a, `{"packed":true}`, 200)
	before := list(0, owner)
	if before.TotalCount != 200 || before.PackedCount != 1 {
		t.Fatal("unexpected full-list fixture")
	}
	wantItems := slices.Clone(before.Items)
	slices.Reverse(wantItems)
	orderIDs := make([]string, len(wantItems))
	for i := range wantItems {
		wantItems[i].Position = i
		orderIDs[i] = wantItems[i].ID
	}
	body, err := json.Marshal(map[string][]string{"itemIds": orderIDs})
	if err != nil {
		t.Fatal(err)
	}
	checkFullOrder := func(got packingList) {
		t.Helper()
		if got.TotalCount != before.TotalCount || got.PackedCount != before.PackedCount || !slices.Equal(got.Items, wantItems) {
			t.Fatal("full reorder changed item metadata, count or position")
		}
	}
	for range 2 {
		var result packingList
		if err := json.Unmarshal(call(0, "PUT", owner+"/order", string(body), 200), &result); err != nil {
			t.Fatal(err)
		}
		checkFullOrder(result)
		checkFullOrder(list(0, owner))
	}
	t.Run("delete packed item and refill full list", func(t *testing.T) {
		want := slices.DeleteFunc(slices.Clone(wantItems), func(item packingItem) bool { return item.ID == a })
		for range 2 {
			var result struct {
				ID                      string
				Deleted                 bool
				TotalCount, PackedCount int
			}
			if err := json.Unmarshal(call(0, "DELETE", owner+"/"+a, "", 200), &result); err != nil ||
				result.ID != a || !result.Deleted || result.TotalCount != 199 || result.PackedCount != 0 {
				t.Fatalf("delete replay result: %+v, %v", result, err)
			}
			got := list(0, owner)
			if got.TotalCount != 199 || got.PackedCount != 0 || !slices.Equal(got.Items, want) {
				t.Fatal("delete replay changed remaining item metadata or counts")
			}
		}
		replacement := uuid.NewString()
		body := `{"name":"Replacement travel adapter","packed":true}`
		for range 2 {
			var result struct {
				Item                    packingItem
				TotalCount, PackedCount int
			}
			if err := json.Unmarshal(call(0, "PUT", owner+"/"+replacement, body, 200), &result); err != nil ||
				result.Item.ID != replacement || result.Item.Name != "Replacement travel adapter" || !result.Item.Packed ||
				result.Item.Position != want[len(want)-1].Position+1 || result.TotalCount != 200 || result.PackedCount != 1 {
				t.Fatalf("refill/replay result: %+v, %v", result, err)
			}
			got := list(0, owner)
			if got.TotalCount != 200 || got.PackedCount != 1 || len(got.Items) != 200 ||
				!slices.Equal(got.Items[:199], want) || got.Items[199] != result.Item {
				t.Fatal("refill/replay changed the remaining list or duplicated replacement")
			}
		}
		call(0, "PUT", owner+"/"+uuid.NewString(), `{"name":"Over capacity"}`, 409)
		if got := list(0, owner); got.TotalCount != 200 || got.PackedCount != 1 || !slices.Equal(got.Items[:199], want) || got.Items[199].ID != replacement {
			t.Fatal("full list was changed by rejected refill")
		}
	})
	if v := list(1, member); v.TotalCount != 1 || v.Items[0].Name != "Personal item" {
		t.Fatal("private list count changed")
	}
	exec("UPDATE travel_trip_members SET accepted=FALSE WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[1])
	call(1, "GET", member, "", 404)
}
