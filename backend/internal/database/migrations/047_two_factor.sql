CREATE TABLE IF NOT EXISTS user_two_factor (
 user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
 secret_encrypted BYTEA NOT NULL,
 enabled BOOLEAN NOT NULL DEFAULT FALSE,
 last_totp_step BIGINT NOT NULL DEFAULT -1,
 recovery_hashes TEXT[] NOT NULL DEFAULT '{}'
);
CREATE TABLE IF NOT EXISTS two_factor_login_tickets (
 token_hash TEXT PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 expires_at TIMESTAMPTZ NOT NULL,
 attempts INT NOT NULL DEFAULT 0 CHECK(attempts BETWEEN 0 AND 5)
);
CREATE INDEX IF NOT EXISTS idx_two_factor_tickets_user ON two_factor_login_tickets(user_id);
CREATE INDEX IF NOT EXISTS idx_two_factor_tickets_expiry ON two_factor_login_tickets(expires_at);
