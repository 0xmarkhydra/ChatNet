package main

import (
	"context"
	"encoding/binary"
	"net"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestOutboxFanoutPublisherIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL/Redis fixture required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	host, _, addrErr := net.SplitHostPort(addr)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" || addrErr != nil || host != "127.0.0.1" {
		t.Fatal("dedicated loopback test_d and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	rdb := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{redis: rdb}
	baseline := func(event realtimeOutboxEvent) error {
		pipe := rdb.Pipeline()
		if err := baselineOutboxDeliveries(event, func(userID int64, data []byte) {
			key := realtimeStreamKey(userID)
			appendRealtimeEvent.Eval(ctx, pipe, []string{key, key + ":outbox:" + event.Key}, data)
		}); err != nil {
			return err
		}
		_, err := pipe.Exec(ctx)
		return err
	}
	for _, kind := range []string{"message", "contact.changed"} {
		for _, n := range []int{1, 10, 100, 1000} {
			event := outboxFanoutFixture(kind, n, kind == "message" && n > 1)
			random := uuid.New()
			offset := int64(binary.BigEndian.Uint64(random[:8])&((1<<50)-1)) + (1 << 51)
			for i := range event.Recipients {
				event.Recipients[i] += offset
			}
			if event.RemovedUserID != 0 {
				event.RemovedUserID += offset
			}
			for i := range event.ContactChanges {
				event.ContactChanges[i].OwnerID += offset
			}
			want := make(map[int64]string, n)
			if err := baselineOutboxDeliveries(event, func(id int64, data []byte) { want[id] = string(data) }); err != nil {
				t.Fatal(err)
			}
			keys := make([]string, 0, n*5)
			events := make([]realtimeOutboxEvent, 4)
			for i := range events {
				events[i] = event
				events[i].Key = uuid.NewString()
			}
			for _, id := range event.Recipients {
				key := realtimeStreamKey(id)
				keys = append(keys, key)
				for _, e := range events {
					keys = append(keys, key+":outbox:"+e.Key)
				}
			}
			if count, err := rdb.Exists(ctx, keys...).Result(); err != nil || count != 0 {
				t.Fatalf("synthetic scope unavailable: %d %v", count, err)
			}
			func() {
				defer func() {
					cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
					defer stop()
					if err := rdb.Del(cleanup, keys...).Err(); err != nil {
						t.Errorf("cleanup: %v", err)
					}
				}()
				for i, e := range events {
					start := time.Now()
					arm := "baseline"
					var err error
					if i == 1 || i == 2 {
						arm = "candidate"
						err = s.publishOutboxEvent(ctx, e)
					} else {
						err = baseline(e)
					}
					if err != nil {
						t.Fatal(err)
					}
					t.Logf("fanout kind=%s recipients=%d arm=%s round=%d elapsed=%s", kind, n, arm, i+1, time.Since(start))
				}
				// Replay all four event keys; each recipient must still have exact four payloads.
				for _, e := range events {
					if err := s.publishOutboxEvent(ctx, e); err != nil {
						t.Fatal(err)
					}
				}
				pipe := rdb.Pipeline()
				queries := make([]*redis.XMessageSliceCmd, 0, n)
				for _, id := range event.Recipients {
					queries = append(queries, pipe.XRange(ctx, realtimeStreamKey(id), "-", "+"))
				}
				if _, err := pipe.Exec(ctx); err != nil {
					t.Fatal(err)
				}
				for i, q := range queries {
					rows, err := q.Result()
					if err != nil || len(rows) != 4 {
						t.Fatalf("recipient stream length=%d err=%v", len(rows), err)
					}
					for _, row := range rows {
						if row.Values["data"] != want[event.Recipients[i]] {
							t.Fatal("recipient payload differs")
						}
					}
				}
				t.Logf("fanout parity kind=%s recipients=%d deliveries=%d duplicates=0", kind, n, 4*n)
			}()
		}
	}
}
