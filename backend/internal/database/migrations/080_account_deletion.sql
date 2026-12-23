CREATE TABLE IF NOT EXISTS account_deletion_requests (
 id BIGSERIAL PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 requested_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 delete_after TIMESTAMPTZ NOT NULL DEFAULT NOW()+INTERVAL '30 days',
 cancelled_at TIMESTAMPTZ,
 notice_sent_at TIMESTAMPTZ,
 CHECK(delete_after>requested_at)
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_account_deletion_pending ON account_deletion_requests(user_id) WHERE cancelled_at IS NULL;
CREATE INDEX IF NOT EXISTS idx_account_deletion_due ON account_deletion_requests(delete_after) WHERE cancelled_at IS NULL;
