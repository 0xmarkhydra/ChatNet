ALTER TABLE conversations ADD COLUMN IF NOT EXISTS saved_owner_id BIGINT REFERENCES users(id) ON DELETE CASCADE;
CREATE UNIQUE INDEX IF NOT EXISTS idx_conversations_saved_owner ON conversations(saved_owner_id);
ALTER TABLE messages ADD COLUMN IF NOT EXISTS saved_kind TEXT CHECK(saved_kind IN ('note','file','location','translation'));
ALTER TABLE messages ADD COLUMN IF NOT EXISTS saved_source_id BIGINT REFERENCES messages(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_saved_message_source ON messages(conversation_id,saved_source_id)
 WHERE saved_source_id IS NOT NULL AND deleted_at IS NULL;
