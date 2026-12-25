CREATE TABLE IF NOT EXISTS conversation_archives (
 conversation_id BIGINT NOT NULL,
 user_id BIGINT NOT NULL,
 archived_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(conversation_id,user_id),
 FOREIGN KEY(conversation_id,user_id) REFERENCES conversation_members(conversation_id,user_id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_conversation_archives_user ON conversation_archives(user_id,conversation_id);
