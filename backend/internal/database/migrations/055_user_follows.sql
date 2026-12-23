CREATE TABLE IF NOT EXISTS user_follows (
 follower_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 followed_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(follower_id,followed_id),
 CHECK(follower_id<>followed_id)
);
CREATE INDEX IF NOT EXISTS idx_user_follows_followed ON user_follows(followed_id,follower_id);
CREATE TABLE IF NOT EXISTS user_follow_notifications (
 id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 actor_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 read_at TIMESTAMPTZ,
 dismissed_at TIMESTAMPTZ,
 UNIQUE(user_id,actor_id),
 CHECK(user_id<>actor_id)
);
CREATE INDEX IF NOT EXISTS idx_user_follow_notifications_recipient ON user_follow_notifications(user_id,id DESC) WHERE dismissed_at IS NULL;
