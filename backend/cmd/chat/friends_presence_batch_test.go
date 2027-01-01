package main

import (
	"context"
	"fmt"
	"os"
	"slices"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"

	contactsdomain "chatnet/cmd/chat/internal/contacts"
)

// The hook observes actual Redis wire commands and injects per-command replies
// after the real isolated Redis processes the pipeline.
type offlineBatchProbe struct {
	batches                                           [][]string
	sizes                                             []int
	denyKey, failExistsKey                            string
	denyGrouped, failTransport, failFallbackTransport bool
}

func (*offlineBatchProbe) DialHook(next redis.DialHook) redis.DialHook          { return next }
func (*offlineBatchProbe) ProcessHook(next redis.ProcessHook) redis.ProcessHook { return next }
func (p *offlineBatchProbe) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, commands []redis.Cmder) error {
		var keys []string
		var mgetSizes []int
		for _, cmd := range commands {
			for _, arg := range cmd.Args()[1:] {
				keys = append(keys, fmt.Sprint(arg))
			}
			if cmd.Name() == "mget" {
				mgetSizes = append(mgetSizes, len(cmd.Args())-1)
			}
		}
		p.batches = append(p.batches, keys)
		p.sizes = append(p.sizes, mgetSizes...)
		if e := next(ctx, commands); e != nil {
			return e
		}
		if p.failTransport || p.failFallbackTransport && len(p.batches) == 2 {
			return context.DeadlineExceeded
		}
		var reply error
		for _, cmd := range commands {
			deny := cmd.Name() == "mget" && p.denyGrouped && len(cmd.Args()) > 2
			deny = deny || cmd.Name() == "mget" && len(cmd.Args()) == 2 && fmt.Sprint(cmd.Args()[1]) == p.denyKey
			deny = deny || cmd.Name() == "exists" && fmt.Sprint(cmd.Args()[1]) == p.failExistsKey
			if deny {
				reply = friendPresenceReplyError{}
				cmd.SetErr(reply)
			}
		}
		return reply
	}
}

func TestFriendPresenceBatchedOfflineIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e := rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	base := time.Now().UnixNano()
	items := make([]contactsdomain.FriendConnection, 7)
	keys := make([]string, len(items))
	var cleanup []string
	for i := range items {
		items[i].ID = base + int64(i)
		keys[i] = presenceKey(items[i].ID)
		cleanup = append(cleanup, keys[i], keys[i]+":offlineSince")
	}
	defer rdb.Del(context.Background(), cleanup...)
	// 0 online, 1 offline timestamp, 2 missing, 3 wrong-type online and
	// wrong-type since, 4 invalid since, 5 another valid since, 6 ineligible.
	pipe := rdb.Pipeline()
	pipe.Set(ctx, keys[0], "online", time.Minute)
	pipe.Set(ctx, keys[0]+":offlineSince", "1", time.Minute)
	pipe.Set(ctx, keys[1]+":offlineSince", "123", time.Minute)
	pipe.HSet(ctx, keys[3], "field", "value")
	pipe.HSet(ctx, keys[3]+":offlineSince", "field", "value")
	pipe.Set(ctx, keys[4]+":offlineSince", "invalid", time.Minute)
	pipe.Set(ctx, keys[5]+":offlineSince", "456", time.Minute)
	pipe.Set(ctx, keys[6], "online", time.Minute)
	pipe.Set(ctx, keys[6]+":offlineSince", "789", time.Minute)
	if _, e := pipe.Exec(ctx); e != nil {
		t.Fatal(e)
	}
	probe := &offlineBatchProbe{}
	rdb.AddHook(probe)
	s := &server{redis: rdb}
	eligible := []int{0, 1, 2, 3, 4, 5}
	reset := func() {
		probe.batches = nil
		probe.sizes = nil
		for i := range items {
			items[i].Online = false
			items[i].OfflineSince = 0
		}
	}
	check := func(wantOnline []int, wantSince map[int]int64) {
		t.Helper()
		for i, item := range items {
			if item.Online != slices.Contains(wantOnline, i) || item.OfflineSince != wantSince[i] {
				t.Fatalf("row %d online=%v since=%d", i, item.Online, item.OfflineSince)
			}
		}
		for _, batch := range probe.batches {
			for _, key := range batch {
				if key == keys[6] || key == keys[6]+":offlineSince" {
					t.Fatal("queried ineligible user")
				}
			}
		}
	}
	t.Run("normal batch", func(t *testing.T) {
		reset()
		s.fillListedFriendPresence(ctx, items, eligible)
		check([]int{0, 3}, map[int]int64{1: 123, 5: 456})
		if len(probe.batches) != 1 || !slices.Equal(probe.sizes, []int{6}) {
			t.Fatalf("batch count %d MGET sizes %v", len(probe.batches), probe.sizes)
		}
	})
	t.Run("multi-key reply error falls back to independent replies", func(t *testing.T) {
		reset()
		probe.denyGrouped = true
		probe.denyKey = keys[1] + ":offlineSince"
		defer func() { probe.denyGrouped = false; probe.denyKey = "" }()
		s.fillListedFriendPresence(ctx, items, eligible)
		check([]int{0, 3}, map[int]int64{5: 456})
		if len(probe.batches) != 2 || !slices.Equal(probe.sizes, []int{6, 1, 1, 1, 1, 1, 1}) {
			t.Fatalf("fallback count %d sizes %v", len(probe.batches), probe.sizes)
		}
	})
	t.Run("individual EXISTS reply error leaves other rows intact", func(t *testing.T) {
		reset()
		probe.failExistsKey = keys[0]
		defer func() { probe.failExistsKey = "" }()
		s.fillListedFriendPresence(ctx, items, eligible)
		check([]int{3}, map[int]int64{0: 1, 1: 123, 5: 456})
		if len(probe.batches) != 1 {
			t.Fatal("unexpected fallback")
		}
	})
	t.Run("transport error never falls back", func(t *testing.T) {
		reset()
		probe.failTransport = true
		defer func() { probe.failTransport = false }()
		s.fillListedFriendPresence(ctx, items, eligible)
		check(nil, nil)
		if len(probe.batches) != 1 {
			t.Fatal("transport fallback")
		}
	})
	t.Run("fallback transport error fails closed", func(t *testing.T) {
		reset()
		probe.denyGrouped = true
		probe.failFallbackTransport = true
		defer func() { probe.denyGrouped = false; probe.failFallbackTransport = false }()
		s.fillListedFriendPresence(ctx, items, eligible)
		check(nil, nil)
		if len(probe.batches) != 2 {
			t.Fatal("unexpected fallback count")
		}
	})
	t.Run("one key reply error does not retry", func(t *testing.T) {
		reset()
		probe.denyKey = keys[1] + ":offlineSince"
		defer func() { probe.denyKey = "" }()
		s.fillListedFriendPresence(ctx, items, []int{1})
		check(nil, nil)
		if len(probe.batches) != 1 {
			t.Fatal("single-key retry")
		}
	})
	t.Run("cap and repeated IDs", func(t *testing.T) {
		reset()
		many := make([]contactsdomain.FriendConnection, friendPresenceBatchSize+1)
		idx := make([]int, len(many))
		for i := range many {
			many[i].ID = items[i%2].ID
			idx[i] = i
		}
		s.fillListedFriendPresence(ctx, many, idx)
		if len(probe.batches) != 2 || !slices.Equal(probe.sizes, []int{friendPresenceBatchSize, 1}) {
			t.Fatalf("cap sizes %v", probe.sizes)
		}
		for i, item := range many {
			if item.Online != (i%2 == 0) || (i%2 == 1 && item.OfflineSince != 123) {
				t.Fatalf("row %d %+v", i, item)
			}
		}
	})
}
