package redisx

import (
	"context"
	"fmt"

	"chatnet/internal/authx"
	"github.com/redis/go-redis/v9"
)

func RealtimeStreamKey(userID int64) string {
	return fmt.Sprintf("chatnet:events:{%d}", userID)
}

// Store resync-allowed updates before publishing to the legacy channel.
var publishRealtime = redis.NewScript(`
local id = redis.call('XADD', KEYS[1], 'MAXLEN', '=', 1000, '*', 'data', ARGV[1])
local now = redis.call('TIME')
local cutoff = (tonumber(now[1]) * 1000 + math.floor(tonumber(now[2]) / 1000) - 86400000) .. '-0'
redis.call('XTRIM', KEYS[1], 'MINID', '=', cutoff)
redis.call('PEXPIRE', KEYS[1], 86400000)
redis.call('PUBLISH', ARGV[2], ARGV[1])
return id
`)

func PublishRealtime(ctx context.Context, client redis.Scripter, userID int64, payload any) error {
	return publishRealtime.Eval(ctx, client, []string{RealtimeStreamKey(userID)}, payload, authx.UserChannel(userID)).Err()
}
