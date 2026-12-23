ALTER TABLE messages ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS expiry_purged_at TIMESTAMPTZ;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS expiry_notified_at TIMESTAMPTZ;
ALTER TABLE IF EXISTS scheduled_messages ADD COLUMN IF NOT EXISTS expires_in_seconds INTEGER NOT NULL DEFAULT 0 CHECK(expires_in_seconds IN (0,3600,86400,604800));
CREATE INDEX IF NOT EXISTS idx_messages_due_expiry ON messages(expires_at,id) WHERE expires_at IS NOT NULL AND expiry_purged_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_messages_expiry_notify ON messages(id) WHERE expiry_purged_at IS NOT NULL AND expiry_notified_at IS NULL;
CREATE OR REPLACE VIEW active_chat_messages AS SELECT * FROM messages WHERE expires_at IS NULL OR expires_at>statement_timestamp();
CREATE TABLE IF NOT EXISTS expired_message_media (
 storage_ref TEXT PRIMARY KEY,
 owner_id BIGINT NOT NULL,
 state TEXT NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','deleted','shared','unowned')),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_expired_message_media_pending ON expired_message_media(created_at) WHERE state='pending';
