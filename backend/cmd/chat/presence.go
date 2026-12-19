package main

import (
	"context"
	"github.com/redis/go-redis/v9"
	"log"
)

// One expiring lease per SSE stream. Keep the existing string key for all
// readers and notify only on transitions between zero and nonzero leases.
var presenceLease = redis.NewScript(`
local now = tonumber(redis.call('TIME')[1])
local before = redis.call('EXISTS', KEYS[1])
redis.call('ZREMRANGEBYSCORE', KEYS[2], '-inf', now)
if ARGV[2] == '1' then
  redis.call('ZADD', KEYS[2], now + 45, ARGV[1])
else
  redis.call('ZREM', KEYS[2], ARGV[1])
end
local last = redis.call('ZREVRANGE', KEYS[2], 0, 0, 'WITHSCORES')
if #last == 0 then
  redis.call('DEL', KEYS[1])
  if before == 1 then
    redis.call('SET', KEYS[3], now, 'EX', 604801)
  end
  return -before
end
redis.call('EXPIREAT', KEYS[2], last[2])
redis.call('SET', KEYS[1], '1', 'EXAT', last[2])
-- An interrupted stream goes offline at lease expiry. Keep seven days of history.
redis.call('SET', KEYS[3], last[2], 'EXAT', tonumber(last[2]) + 604801)
return 1 - before
`)

func (s *server) updatePresence(ctx context.Context, uid int64, connection string, connected bool) {
	key := presenceKey(uid)
	change, err := presenceLease.Run(ctx, s.redis, []string{key, key + ":streams", key + ":offlineSince"}, connection, connected).Int()
	if err != nil {
		if ctx.Err() == nil {
			log.Printf("presence lease: %v", err)
		}
		return
	}
	if change == 0 {
		return
	}
	// Only accepted, unblocked friends can receive an anonymous invalidation.
	rows, err := s.db.Query(ctx, `
        SELECT CASE WHEN fc.user_low=$1 THEN fc.user_high ELSE fc.user_low END
        FROM friend_connections fc JOIN users u ON u.id=$1
        WHERE u.show_online_status AND fc.status='accepted'
          AND (fc.user_low=$1 OR fc.user_high=$1)
          AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
            (b.blocker_id=fc.user_low AND b.blocked_id=fc.user_high) OR
            (b.blocker_id=fc.user_high AND b.blocked_id=fc.user_low))`, uid)
	if err != nil {
		return
	}
	defer rows.Close()
	pipe := s.redis.Pipeline()
	for rows.Next() {
		var id int64
		if rows.Scan(&id) != nil {
			return
		}
		pipe.Publish(ctx, userChannel(id), `{"type":"presence.changed"}`)
	}
	if rows.Err() == nil && pipe.Len() > 0 {
		_, _ = pipe.Exec(ctx)
	}
}
