-- Additive notification inbox; share the legacy sequence to keep numeric IDs unique
-- across both stores during a rolling deployment.
ALTER TABLE post_mentions ADD COLUMN IF NOT EXISTS dismissed_at TIMESTAMPTZ;

CREATE TABLE IF NOT EXISTS activity_notifications (
    id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    actor_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('reaction','comment','reply','group_activity','group_vote')),
    post_id BIGINT REFERENCES posts(id) ON DELETE CASCADE,
    comment_id BIGINT REFERENCES comments(id) ON DELETE CASCADE,
    conversation_id BIGINT REFERENCES conversations(id) ON DELETE CASCADE,
    activity_id BIGINT REFERENCES group_activities(id) ON DELETE CASCADE,
    event_id BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    read_at TIMESTAMPTZ,
    dismissed_at TIMESTAMPTZ,
    CHECK (user_id <> actor_id),
    CHECK ((kind = 'reaction' AND post_id IS NOT NULL AND comment_id IS NULL AND conversation_id IS NULL AND activity_id IS NULL)
        OR (kind IN ('comment','reply') AND post_id IS NOT NULL AND comment_id IS NOT NULL AND conversation_id IS NULL AND activity_id IS NULL)
        OR (kind IN ('group_activity','group_vote') AND post_id IS NULL AND comment_id IS NULL AND conversation_id IS NOT NULL AND activity_id IS NOT NULL)),
    UNIQUE(user_id, actor_id, kind, event_id)
);
CREATE INDEX IF NOT EXISTS idx_activity_notifications_recipient
    ON activity_notifications(user_id,id DESC) WHERE dismissed_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_activity_notifications_unread
    ON activity_notifications(user_id,id DESC) WHERE read_at IS NULL AND dismissed_at IS NULL;
