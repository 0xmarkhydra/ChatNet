CREATE TABLE IF NOT EXISTS account_data_exports (
 id BIGSERIAL PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 status TEXT NOT NULL DEFAULT 'queued' CHECK(status IN ('queued','ready','expired')),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 expires_at TIMESTAMPTZ,
 size_bytes BIGINT NOT NULL DEFAULT 0 CHECK(size_bytes>=0),
 notified_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS idx_account_export_user ON account_data_exports(user_id,created_at DESC);
CREATE INDEX IF NOT EXISTS idx_account_export_queue ON account_data_exports(id) WHERE status='queued';
CREATE TABLE IF NOT EXISTS account_data_export_chunks (
 export_id BIGINT NOT NULL REFERENCES account_data_exports(id) ON DELETE CASCADE,
 part INTEGER NOT NULL CHECK(part>=0),
 content BYTEA NOT NULL CHECK(octet_length(content) BETWEEN 1 AND 65536),
 PRIMARY KEY(export_id,part)
);
-- Each worker claim spends one attempt and moves available_at past its lease or
-- backoff. A queued row with no attempts left and available_at reached has failed.
-- Both columns restart when the archive is ready and then track the email.
ALTER TABLE account_data_exports ADD COLUMN IF NOT EXISTS attempts INTEGER NOT NULL DEFAULT 0;
ALTER TABLE account_data_exports ADD COLUMN IF NOT EXISTS available_at TIMESTAMPTZ NOT NULL DEFAULT NOW();
