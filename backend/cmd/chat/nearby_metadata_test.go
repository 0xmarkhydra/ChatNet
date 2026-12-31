package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestNearbyMetadataAtomicRecheckIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	ctx := context.Background()
	r := redis.NewClient(&redis.Options{Addr: addr})
	defer r.Close()
	prefix := fmt.Sprintf("nearby-metadata-test:%d", time.Now().UnixNano())
	keys := []string{prefix + ":cache", prefix + ":active", prefix + ":presence"}
	defer r.Del(ctx, keys...)
	if err := r.ZAdd(ctx, keys[0], redis.Z{Member: "7", Score: 1000}, redis.Z{Member: "8", Score: 1001}).Err(); err != nil {
		t.Fatal(err)
	}
	if err := r.ZAdd(ctx, keys[1], redis.Z{Member: "7", Score: 800}).Err(); err != nil {
		t.Fatal(err)
	}
	if err := r.SAdd(ctx, keys[2], "non-string presence").Err(); err != nil {
		t.Fatal(err)
	}
	got, err := nearbyMetadataScript.Run(ctx, r, keys, "7", 3, "8", 0, "9", 3).StringSlice()
	if err != nil || !reflect.DeepEqual(got, []string{"7", "1000", "800", "1", "8", "1001", "", "0"}) {
		t.Fatalf("lookup=%v err=%v", got, err)
	}
	// A manual opt-out after the radius lookup must still exclude the candidate.
	if err := r.ZRem(ctx, keys[0], "7").Err(); err != nil {
		t.Fatal(err)
	}
	got, err = nearbyMetadataScript.Run(ctx, r, keys, "7", 3).StringSlice()
	if err != nil || len(got) != 0 {
		t.Fatalf("opt-out=%v err=%v", got, err)
	}
	if err := r.Set(ctx, keys[1], "wrong type", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	if err := nearbyMetadataScript.Run(ctx, r, keys, "8", 0).Err(); err == nil {
		t.Fatal("invalid expiry data silently accepted")
	}
}

func TestNearbyMetadataAPIPrivacyIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	cfg.MaxConns = 1
	qt := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = qt
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("nearby_api_%d", time.Now().UnixNano())
	oldKeys := nearbyKeys
	nearbyKeys = []string{prefix + ":geo", prefix + ":active", prefix + ":cache"}
	keys := append([]string{}, nearbyKeys...)
	defer func() { nearbyKeys = oldKeys }()
	var ids []int64
	defer func() {
		if err := rdb.Del(context.Background(), keys...).Err(); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(context.Background(), `DELETE FROM users WHERE id=ANY($1::bigint[])`, ids); err != nil {
			t.Error(err)
		}
	}()
	for i := 0; i < 9; i++ {
		name := fmt.Sprintf("%s_%d", prefix, i)
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name,show_online_status) VALUES($1,$2,'!',$2,$3) RETURNING id`, name+"@example.invalid", name, i != 3).Scan(&id); err != nil {
			t.Fatal(err)
		}
		ids = append(ids, id)
		if i == 0 {
			continue
		}
		key := presenceKey(id)
		keys = append(keys, key)
		if err := rdb.SAdd(ctx, key, "present").Err(); err != nil {
			t.Fatal(err)
		}
		lon := 106.69 + float64(i)*0.0001
		if i == 8 {
			lon = 105.8
		}
		if err := nearbyScript.Run(ctx, rdb, nearbyKeys, "find", strconv.FormatInt(id, 10), lon, 10.77, 5).Err(); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)`, ids[0], ids[4], ids[5]); err != nil {
		t.Fatal(err)
	}
	// An inactive user is visible until cache expiry; a disabled or expired user is not.
	if err := rdb.ZAdd(ctx, nearbyKeys[1], redis.Z{Score: 1, Member: strconv.FormatInt(ids[2], 10)}).Err(); err != nil {
		t.Fatal(err)
	}
	if err := nearbyScript.Run(ctx, rdb, nearbyKeys, "remove", strconv.FormatInt(ids[6], 10)).Err(); err != nil {
		t.Fatal(err)
	}
	if err := rdb.ZAdd(ctx, nearbyKeys[2], redis.Z{Score: 1, Member: strconv.FormatInt(ids[7], 10)}).Err(); err != nil {
		t.Fatal(err)
	}
	rate := "chatnet:nearby:rate:" + strconv.FormatInt(ids[0], 10)
	keys = append(keys, rate)
	// Warm script cache so command budget is independent of EVALSHA cold misses.
	if err := nearbyMetadataScript.Run(ctx, rdb, []string{nearbyKeys[2], nearbyKeys[1]}).Err(); err != nil {
		t.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", ids[0], prefix+"_0", "viewer")
	if err != nil {
		t.Fatal(err)
	}
	req := func() *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodPost, "/api/users/nearby", strings.NewReader(`{"latitude":10.77,"longitude":106.69,"radiusKm":5}`))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db, redis: rdb}).findNearby)).ServeHTTP(w, r)
		return w
	}
	qt.queries.Store(0)
	rt.trips.Store(0)
	rt.commands.Store(0)
	w := req()
	var got struct {
		Users []struct {
			ID           int64     `json:"id"`
			Online       bool      `json:"online"`
			NearbyActive bool      `json:"nearbyActive"`
			DistanceKm   float64   `json:"distanceKm"`
			Updated      time.Time `json:"locationUpdatedAt"`
		} `json:"users"`
	}
	if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got.Users) != 3 || w.Header().Get("Cache-Control") != "no-store" || strings.Contains(w.Body.String(), "latitude") || strings.Contains(w.Body.String(), "longitude") {
		t.Fatalf("status=%d result=%s", w.Code, w.Body.String())
	}
	if qt.queries.Load() != 1 || rt.trips.Load() != 3 || rt.commands.Load() != 3 {
		t.Fatalf("SQL=%d Redis trips=%d commands=%d", qt.queries.Load(), rt.trips.Load(), rt.commands.Load())
	}
	for i, u := range got.Users {
		if u.ID != ids[i+1] || u.Online != (i != 2) || u.NearbyActive != (i != 1) || u.Updated.IsZero() || (i > 0 && u.DistanceKm < got.Users[i-1].DistanceKm) {
			t.Fatalf("candidate %d: %+v", i, u)
		}
	}
	if w := req(); w.Code != 429 || w.Header().Get("Retry-After") != "10" {
		t.Fatal("rate limit changed")
	}
}
