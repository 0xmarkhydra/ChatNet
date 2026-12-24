CREATE TABLE IF NOT EXISTS account_security_events (
 id BIGSERIAL PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 kind TEXT NOT NULL CHECK(kind IN ('login','login_failed','password_changed','two_factor_enabled','two_factor_disabled','qr_login','other_session_revoked','data_export_requested','data_export_downloaded')),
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
-- Databases created before the data export events keep the shorter list.
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='account_security_events'::regclass
  AND conname='account_security_events_kind_check' AND pg_get_constraintdef(oid) LIKE '%data_export_downloaded%') THEN
  ALTER TABLE account_security_events DROP CONSTRAINT IF EXISTS account_security_events_kind_check,
   ADD CONSTRAINT account_security_events_kind_check CHECK(kind IN ('login','login_failed','password_changed','two_factor_enabled','two_factor_disabled','qr_login','other_session_revoked','data_export_requested','data_export_downloaded'));
 END IF;
END $$;
