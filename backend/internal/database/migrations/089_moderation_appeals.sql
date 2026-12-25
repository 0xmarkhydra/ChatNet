ALTER TABLE posts ADD COLUMN IF NOT EXISTS moderation_removed_at TIMESTAMPTZ;
ALTER TABLE comments ADD COLUMN IF NOT EXISTS moderation_removed_at TIMESTAMPTZ;
ALTER TABLE stories ADD COLUMN IF NOT EXISTS moderation_removed_at TIMESTAMPTZ;
CREATE TABLE IF NOT EXISTS moderation_decisions(
 id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
 target_type TEXT NOT NULL CHECK(target_type IN ('post','comment','story','place_review')),
 target_id BIGINT NOT NULL,
 author_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 moderator_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
 reason TEXT NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 1000),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 appeal_reason TEXT CHECK(char_length(appeal_reason) BETWEEN 1 AND 1000),
 appeal_at TIMESTAMPTZ,
 appeal_state TEXT CHECK(appeal_state IN ('pending','kept','restored')),
 appeal_reviewer BIGINT REFERENCES users(id) ON DELETE SET NULL,
 appeal_reviewed_at TIMESTAMPTZ,
 restored_at TIMESTAMPTZ,
 read_at TIMESTAMPTZ,
 dismissed_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_moderation_decision_active ON moderation_decisions(target_type,target_id) WHERE restored_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_moderation_decision_author ON moderation_decisions(author_id,id DESC);
CREATE INDEX IF NOT EXISTS idx_moderation_appeal_queue ON moderation_decisions(appeal_state,id DESC) WHERE appeal_state IS NOT NULL;
