package main

import (
	"context"
	"strconv"
	"time"

	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func (s *server) translation() translationUseCase {
	info := s.ai.info()
	uc := translationUseCase{
		provider: &s.ai,
		messages: postgresTranslationMessages{db: s.db, provider: info.name, model: info.model},
	}
	if s.redis != nil {
		uc.cache = redisTranslationCache{client: s.redis}
		uc.quota = redisTranslationQuota{limiter: ratelimit.Limiter{Redis: s.redis}, scope: "translate:text", limit: translateCallsPerMinute}
	}
	return uc
}

// Provider calls allowed per user per minute. Cache hits do not count, so a
// chat that re-translates seen messages is not slowed down.
const (
	translateCallsPerMinute = 60
	bundleCallsPerMinute    = 10
)

type redisTranslationQuota struct {
	limiter ratelimit.Limiter
	scope   string
	limit   int64
}

func (q redisTranslationQuota) allow(ctx context.Context, userID int64) (bool, error) {
	allowed, _, err := q.limiter.Allow(ctx, q.scope, strconv.FormatInt(userID, 10), q.limit, time.Minute)
	return allowed, err
}

type postgresTranslationMessages struct {
	db              *pgxpool.Pool
	provider, model string
}

func (m postgresTranslationMessages) memberMessage(ctx context.Context, messageID, userID int64, target string) (text, stored string, err error) {
	err = m.db.QueryRow(ctx, `
			SELECT m.text, COALESCE(mt.translated_text,'')
			FROM messages m
			JOIN conversation_members cm
			  ON cm.conversation_id=m.conversation_id AND cm.user_id=$2
			LEFT JOIN message_translations mt
			  ON mt.message_id=m.id AND mt.target_language=$3
			WHERE m.id=$1`, messageID, userID, target).Scan(&text, &stored)
	return
}

func (m postgresTranslationMessages) saveMessageTranslation(ctx context.Context, messageID int64, target, translated string) error {
	_, err := m.db.Exec(ctx, `
		INSERT INTO message_translations(
			message_id,target_language,translated_text,provider,model,updated_at
		)
		VALUES($1,$2,$3,$4,$5,NOW())
		ON CONFLICT(message_id,target_language) DO UPDATE SET
			translated_text=EXCLUDED.translated_text,
			provider=EXCLUDED.provider,
			model=EXCLUDED.model,
			updated_at=NOW()`,
		messageID, target, translated, m.provider, m.model)
	return err
}

type redisTranslationCache struct{ client *redis.Client }

func (r redisTranslationCache) get(ctx context.Context, key string) (string, error) {
	return r.client.Get(ctx, key).Result()
}

func (r redisTranslationCache) set(ctx context.Context, key, value string, ttl time.Duration) error {
	return r.client.Set(ctx, key, value, ttl).Err()
}
