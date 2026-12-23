CREATE TABLE IF NOT EXISTS account_security_events (
 id BIGSERIAL PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 kind TEXT NOT NULL CHECK(kind IN ('login','login_failed','password_changed','two_factor_enabled','two_factor_disabled','qr_login','other_session_revoked')),
 browser TEXT NOT NULL,
 device_type TEXT NOT NULL,
 network_hint TEXT NOT NULL DEFAULT '',
 new_device BOOLEAN NOT NULL DEFAULT FALSE,
 attempts INTEGER NOT NULL DEFAULT 1 CHECK(attempts>0),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_security_events_owner ON account_security_events(user_id,id DESC);
CREATE INDEX IF NOT EXISTS idx_security_events_retention ON account_security_events(created_at);
CREATE UNIQUE INDEX IF NOT EXISTS idx_security_failed_bucket ON account_security_events(user_id,browser,device_type,network_hint,created_at) WHERE kind='login_failed';
