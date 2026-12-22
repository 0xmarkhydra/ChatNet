-- Additive migration for per-user PIN Chat Lock (CHATNET_CHAT_LOCK_SPEC.md).
CREATE TABLE IF NOT EXISTS user_chat_locks (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    pin_hash TEXT NOT NULL,
    failed_attempts INT NOT NULL DEFAULT 0,
    locked_until TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS locked_at TIMESTAMPTZ;
