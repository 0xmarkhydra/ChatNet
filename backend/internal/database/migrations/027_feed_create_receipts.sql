-- Durable Feed create receipts. A receipt is inserted and finalized in the
-- SAME transaction as the Post/Comment/Story write. Never commit pending rows.
CREATE TABLE IF NOT EXISTS feed_create_receipts (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    operation VARCHAR(80) NOT NULL,
    idempotency_key VARCHAR(100) NOT NULL,
    request_hash BYTEA NOT NULL CHECK (octet_length(request_hash) = 32),
    resource_id BIGINT NOT NULL DEFAULT 0 CHECK (resource_id >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, operation, idempotency_key)
);
CREATE INDEX IF NOT EXISTS idx_feed_create_receipts_created_at
    ON feed_create_receipts(created_at);