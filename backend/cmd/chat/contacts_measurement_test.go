package main

import (
	"bytes"
	"compress/gzip"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

// Run against disposable local PostgreSQL and Redis. The fixture owns its schema.
func TestContactsPilotMeasurements(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" || os.Getenv("CHATNET_TEST_DATABASE_URL") == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	host, _, err := net.SplitHostPort(addr)
	if err != nil || !isLocalFriendVolumeHost(host) {
		t.Fatal("measurement requires local Redis")
	}
	db := newChatVolumeFixturePool(t, nil)
	ctx := context.Background()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { _ = rdb.Close() })
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var owner int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
        VALUES('owner@example.invalid','owner','!','Owner') RETURNING id`).Scan(&owner); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `WITH peers AS (
        INSERT INTO users(email,username,password_hash,display_name)
        SELECT 'peer'||i||'@example.invalid','peer'||i,'!','Peer '||i FROM generate_series(1,100) i RETURNING id
    ) INSERT INTO friend_connections(user_low,user_high,requested_by,status)
      SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM peers`, owner); err != nil {
		t.Fatal(err)
	}
	token, err := authx.Sign("contacts-measurement", owner, "owner", "Owner")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	t.Setenv("CHATNET_CONTACTS_ENTITY_PILOT", "1")
	legacy := authx.Middleware("contacts-measurement", http.HandlerFunc(s.listFriends))
	pilot := authx.Middleware("contacts-measurement", http.HandlerFunc(s.listEntityContacts))
	call := func(handler http.Handler, path, etag string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodGet, path, nil)
		r.Header.Set("Authorization", "Bearer "+token)
		if etag != "" {
			r.Header.Set("If-None-Match", etag)
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	first := call(pilot, "/api/v1/entities/contacts?limit=100", "")
	if first.Code != 200 {
		t.Fatalf("pilot: %d %s", first.Code, first.Body.String())
	}
	etag := first.Header().Get("ETag")
	measure := func(name string, handler http.Handler, path, tag string, status int) {
		t.Helper()
		for range 5 {
			if w := call(handler, path, tag); w.Code != status {
				t.Fatalf("%s: %d", name, w.Code)
			}
		}
		latencies := make([]time.Duration, 50)
		var body []byte
		for i := range latencies {
			start := time.Now()
			w := call(handler, path, tag)
			latencies[i] = time.Since(start)
			if w.Code != status {
				t.Fatalf("%s: %d", name, w.Code)
			}
			body = w.Body.Bytes()
		}
		slices.Sort(latencies)
		var compressed bytes.Buffer
		if len(body) > 0 {
			z := gzip.NewWriter(&compressed)
			if _, err := z.Write(body); err != nil {
				t.Fatal(err)
			}
			if err := z.Close(); err != nil {
				t.Fatal(err)
			}
		}
		t.Logf("%s status=%d bytes=%d gzip=%d p95=%s requests=50", name, status, len(body), compressed.Len(), latencies[47])
	}
	measure("legacy-first", legacy, "/api/friends", "", 200)
	measure("pilot-first", pilot, "/api/v1/entities/contacts?limit=100", "", 200)
	measure("pilot-unchanged", pilot, "/api/v1/entities/contacts?limit=100", etag, 304)
	if _, err := db.Exec(ctx, `INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname) VALUES($1,$2,'Changed')`, owner, owner+1); err != nil {
		t.Fatal(err)
	}
	measure("pilot-one-change-full-response", pilot, "/api/v1/entities/contacts?limit=100", etag, 200)

	livePath := "/api/v1/entities/contacts?sync=1&limit=100"
	live := call(pilot, livePath, "")
	var snapshot struct {
		Meta struct {
			Revisions map[string]int64 `json:"revisions"`
		} `json:"meta"`
	}
	if live.Code != 200 || json.Unmarshal(live.Body.Bytes(), &snapshot) != nil {
		t.Fatal("invalid live snapshot")
	}
	revision := snapshot.Meta.Revisions["contact:all"]
	measure("live-first", pilot, livePath, "", 200)
	measure("live-unchanged", pilot, livePath, live.Header().Get("ETag"), 304)
	if _, err := db.Exec(ctx, `UPDATE friend_contact_metadata SET nickname='Changed again' WHERE owner_id=$1 AND contact_id=$2`, owner, owner+1); err != nil {
		t.Fatal(err)
	}
	measure("live-one-change-delta", pilot, fmt.Sprintf("/api/v1/entities/contacts?sync=1&since=%d", revision), "", 200)

	key := "chatnet:measurement:contacts:" + uuid.NewString()
	t.Cleanup(func() { _ = rdb.Del(context.Background(), key).Err() })
	pipe := rdb.Pipeline()
	for i := range 1000 {
		pipe.XAdd(ctx, &redis.XAddArgs{Stream: key, MaxLen: 1000, Values: map[string]any{"data": fmt.Sprintf(`{"type":"contact.updated","id":%d}`, i+1)}})
	}
	if _, err := pipe.Exec(ctx); err != nil {
		t.Fatal(err)
	}
	memory, err := rdb.MemoryUsage(ctx, key).Result()
	if err != nil {
		t.Fatal(err)
	}
	t.Logf("redis-stream-1000 memory=%d bytes", memory)

	stream := "chatnet:measurement:live-contacts:" + uuid.NewString()
	keys := make([]string, 0, 1001)
	keys = append(keys, stream)
	pipe = rdb.Pipeline()
	for i := range 1000 {
		dedup := fmt.Sprintf("%s:outbox:%d", stream, i)
		keys = append(keys, dedup)
		appendRealtimeEvent.Eval(ctx, pipe, []string{stream, dedup}, fmt.Sprintf(`{"type":"contact.changed","revision":%d}`, i+1))
	}
	t.Cleanup(func() { _ = rdb.Del(context.Background(), keys...).Err() })
	if _, err := pipe.Exec(ctx); err != nil {
		t.Fatal(err)
	}
	streamMemory, err := rdb.MemoryUsage(ctx, stream).Result()
	if err != nil {
		t.Fatal(err)
	}
	dedupMemory := int64(0)
	for _, key := range keys[1:] {
		usage, err := rdb.MemoryUsage(ctx, key).Result()
		if err != nil {
			t.Fatal(err)
		}
		dedupMemory += usage
	}
	t.Logf("live-redis-1000 stream=%d dedup=%d bytes", streamMemory, dedupMemory)
}
