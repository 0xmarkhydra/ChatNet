package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelOfflineScopedPlacesIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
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
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	prefix := "offline-places-" + uuid.NewString() + "-"
	// Remove only the synthetic catalog rows after trip/user cleanup.
	defer db.Exec(context.Background(), "DELETE FROM places WHERE left(id,length($1))=$1", prefix)
	const secret = "offline-places-test"
	var ids [3]int64
	var names, tokens, sessions [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("offline_places_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", names[i]+"-fixture", id, sid)
		tokens[i], err = authx.Sign(secret, id, names[i], names[i], sid)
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
				owned = append(owned, fmt.Sprintf("chatnet:rate:feed:travel-offline:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("offline places fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("offline places fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("offline places fixture keys remain", err)
		}
	}()
	trip, other := uuid.NewString(), uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2,'fixture','fixture','2026-01-01','2026-01-02'),($3,$4,'other','other','2026-01-01','2026-01-02')", ids[0], trip, ids[2], other)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2,$3,true)", ids[0], trip, ids[1])
	exec(`INSERT INTO places(id,name,kind,province_code,latitude,longitude,source)
 SELECT $1||lpad(i::text,5,'0'),'fixture','poi','01',21,105,'fixture' FROM generate_series(1,10003)i`, prefix)
	first, second, deleted, unrelated := prefix+"00001", prefix+"00002", prefix+"10002", prefix+"10003"
	exec(`INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,position,deleted_at)
 VALUES($1,$2,$3,'2026-01-01','first',$4,0,NULL),
 ($1,$2,$5,'2026-01-01','duplicate',$4,1,NULL),
 ($1,$2,$6,'2026-01-01','deleted',$7,2,now()),
 ($1,$2,$8,'2026-01-01','no place',NULL,3,NULL),
 ($9,$10,$11,'2026-01-01','unrelated',$12,0,NULL)`,
		ids[0], trip, uuid.NewString(), first, uuid.NewString(), uuid.NewString(), deleted, uuid.NewString(), ids[2], other, uuid.NewString(), unrelated)
	exec("INSERT INTO travel_trip_places(user_id,trip_id,place_id) VALUES($1,$2,$3),($1,$2,$4),($5,$6,$7)", ids[0], trip, first, second, ids[2], other, unrelated)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.mountTravelPassport(mux)
	owner := "/api/feed/travel/me/trips/" + trip + "/offline-package"
	shared := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/offline-package"
	request := func(actor int, path, etag string, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest("GET", path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if etag != "" {
			r.Header.Set("If-None-Match", etag)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("actor %d: status=%d want=%d", actor, w.Code, status)
		}
		return w
	}
	places := func(w *httptest.ResponseRecorder) []string {
		t.Helper()
		var p travelOfflinePackage
		if err := json.Unmarshal(w.Body.Bytes(), &p); err != nil {
			t.Fatal(err)
		}
		out := make([]string, len(p.Places))
		for i, v := range p.Places {
			out[i] = v.ID
			if v.Latitude != 21 || v.Longitude != 105 || v.Name != "fixture" {
				t.Fatal("place metadata changed")
			}
		}
		return out
	}
	ow, mw := request(0, owner, "", 200), request(1, shared, "", 200)
	if !slices.Equal(places(ow), []string{first, second}) || !slices.Equal(places(mw), []string{first}) {
		t.Fatal("offline place scope or deduplication changed")
	}
	request(2, shared, "", 404)
	if w := request(1, shared, mw.Header().Get("ETag"), 304); w.Body.Len() != 0 {
		t.Fatal("304 has body")
	}
	// Exactly 10000 unique eligible places succeeds, despite duplicate stage/saved IDs.
	exec(`INSERT INTO travel_trip_places(user_id,trip_id,place_id)
 SELECT $1,$2,$3||lpad(i::text,5,'0') FROM generate_series(3,10000)i`, ids[0], trip, prefix)
	capOwner := request(0, owner, "", 200)
	got := places(capOwner)
	if len(got) != offlineMaxItems || got[0] != first || got[len(got)-1] != prefix+"10000" || !slices.IsSorted(got) {
		t.Fatal("exact cap or ordering changed")
	}
	// The extra owner-only place trips the cap, but cannot affect the member.
	exec("INSERT INTO travel_trip_places(user_id,trip_id,place_id) VALUES($1,$2,$3)", ids[0], trip, prefix+"10001")
	for _, validator := range []string{capOwner.Header().Get("ETag"), "*"} {
		w := request(0, owner, validator, 413)
		var e map[string]any
		if err := json.Unmarshal(w.Body.Bytes(), &e); err != nil || len(e) != 1 || e["error"] != "offline package too large" ||
			w.Header().Get("ETag") != "" || w.Header().Get("X-Offline-Expires-At") != "" ||
			w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("oversized place package exposed data or cache metadata")
		}
	}
	if w := request(1, shared, mw.Header().Get("ETag"), 304); w.Body.Len() != 0 {
		t.Fatal("owner-only excess invalidated the member package")
	}
	if !slices.Equal(places(request(1, shared, "", 200)), []string{first}) {
		t.Fatal("owner-only excess leaked to member")
	}
	exec("DELETE FROM travel_trip_places WHERE user_id=$1 AND trip_id=$2::uuid AND place_id=$3", ids[0], trip, prefix+"10001")
	if w := request(0, owner, capOwner.Header().Get("ETag"), 304); w.Body.Len() != 0 {
		t.Fatal("removing excess did not restore the original package")
	}
	// Revocation precedes ETag/cache access.
	exec("UPDATE travel_trip_members SET accepted=false WHERE user_id=$1 AND trip_id=$2 AND member_id=$3", ids[0], trip, ids[1])
	request(1, shared, mw.Header().Get("ETag"), 404)
}
