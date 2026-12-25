package main

import (
	"context"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/ratelimit"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func (s *server) translation() translationUseCase {
	info := s.ai.info()
	uc := translationUseCase{
		provider: &s.ai,
		messages: postgresTranslationMessages{db: s.db, redis: s.redis, provider: info.name, model: info.model},
		history:  postgresTranslationHistory{s: s},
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
	redis           *redis.Client
	provider, model string
}

// notHiddenByBlockSQL keeps the chat history's rule: in groups, a block in
// either direction hides the other person's messages from viewer.
func notHiddenByBlockSQL(message, viewer string) string {
	return `(EXISTS(SELECT 1 FROM conversations dc WHERE dc.id=` + message + `.conversation_id AND dc.type='direct')
	  OR NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
	    (b.blocker_id=` + viewer + ` AND b.blocked_id=` + message + `.user_id) OR (b.blocked_id=` + viewer + ` AND b.blocker_id=` + message + `.user_id)))`
}

func (m postgresTranslationMessages) memberMessage(ctx context.Context, messageID, userID int64, target string) (memberMessage, error) {
	var out memberMessage
	var locked bool
	err := m.db.QueryRow(ctx, `
			SELECT m.text, COALESCE(mt.translated_text,''),m.expires_at,EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.private),cm.locked_at IS NOT NULL
			FROM active_chat_messages m
			JOIN conversation_members cm
			  ON cm.conversation_id=m.conversation_id AND cm.user_id=$2
			LEFT JOIN message_translations mt
			  ON mt.message_id=m.id AND mt.target_language=$3
			WHERE m.id=$1 AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
			  AND m.id>cm.cleared_through_message_id AND `+notHiddenByBlockSQL("m", "$2")+``,
		messageID, userID, target).Scan(&out.text, &out.stored, &out.expiresAt, &out.private, &locked)
	if err != nil || !locked {
		return out, err
	}
	// A locked chat is readable only in a session that entered the PIN.
	claims, ok := authx.ClaimsFromContext(ctx)
	if !ok || !authx.ChatLockUnlocked(ctx, m.redis, userID, authx.ChatLockSession(claims.SessionID)) {
		return memberMessage{}, errMessageNotFound
	}
	return out, nil
}

// saveMessageTranslation writes only while the message is still visible to
// viewer; FOR SHARE keeps a concurrent expiry or removal from slipping past.
func (m postgresTranslationMessages) saveMessageTranslation(ctx context.Context, messageID int64, target, translated string, viewer int64) error {
	tag, err := m.db.Exec(ctx, `
		INSERT INTO message_translations(
			message_id,target_language,translated_text,provider,model,updated_at
		)
		SELECT $1,$2,$3,$4,$5,NOW() FROM active_chat_messages m WHERE m.id=$1 AND m.deleted_at IS NULL AND chat_channel_visible(m.conversation_id,m.channel_id,$6) AND `+notHiddenByBlockSQL("m", "$6")+` FOR SHARE
		ON CONFLICT(message_id,target_language) DO UPDATE SET
			translated_text=EXCLUDED.translated_text,
			provider=EXCLUDED.provider,
			model=EXCLUDED.model,
			updated_at=NOW()`,
		messageID, target, translated, m.provider, m.model, viewer)
	if err == nil && tag.RowsAffected() == 0 {
		return errMessageExpired
	}
	return err
}

func (m postgresTranslationMessages) automaticTarget(ctx context.Context, messageID, viewer int64) (bool, string, error) {
	var enabled bool
	var selected, roomType string
	err := m.db.QueryRow(ctx, `SELECT policy.effective_auto,policy.effective_target,policy.room_type FROM active_chat_messages m
 JOIN LATERAL conversation_translation_policy(m.conversation_id,$2) policy ON TRUE
 WHERE m.id=$1 AND m.deleted_at IS NULL AND chat_channel_visible(m.conversation_id,m.channel_id,$2)`, messageID, viewer).Scan(&enabled, &selected, &roomType)
	if err != nil {
		return false, "", err
	}
	// The server cannot read end-to-end encrypted direct messages.
	if roomType == "direct" && config.Env("CHATNET_E2EE_EXPERIMENTAL", "") == "1" && config.Env("CHATNET_E2EE_AUTO_DEFAULT", "") == "1" {
		enabled = false
	}
	return enabled, selected, nil
}

type postgresTranslationHistory struct{ s *server }

func (h postgresTranslationHistory) lookup(ctx context.Context, userID int64, id uuid.UUID, text, target string) (string, bool, error) {
	return lookupHistory(ctx, h.s.db, userID, id, text, target)
}

func (h postgresTranslationHistory) save(ctx context.Context, userID int64, id uuid.UUID, text, target, translated string) (string, error) {
	return h.s.saveHistory(ctx, userID, id, text, target, translated)
}

type redisTranslationCache struct{ client *redis.Client }

func (r redisTranslationCache) get(ctx context.Context, key string) (string, error) {
	return r.client.Get(ctx, key).Result()
}

func (r redisTranslationCache) set(ctx context.Context, key, value string, ttl time.Duration) error {
	return r.client.Set(ctx, key, value, ttl).Err()
}
