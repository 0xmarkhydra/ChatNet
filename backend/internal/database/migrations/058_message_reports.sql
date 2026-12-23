CREATE TABLE IF NOT EXISTS message_reports (
 id BIGINT PRIMARY KEY DEFAULT nextval('feed_reports_id_seq'),
 reporter_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 reported_user_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
 conversation_id BIGINT NOT NULL,
 target_id BIGINT NOT NULL,
 encrypted BOOLEAN NOT NULL DEFAULT FALSE,
 consent BOOLEAN NOT NULL DEFAULT FALSE,
 reason TEXT NOT NULL CHECK(char_length(reason) BETWEEN 1 AND 500),
 snapshot TEXT NOT NULL DEFAULT '',
 snapshot_attachments JSONB NOT NULL DEFAULT '[]'::jsonb,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','dismissed','removed')),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 reviewed_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
 reviewed_at TIMESTAMPTZ,
 UNIQUE(reporter_id,encrypted,target_id),
 CHECK(reporter_id<>reported_user_id),
 CHECK(NOT encrypted OR (snapshot='' OR consent)),
 CHECK(NOT encrypted OR snapshot_attachments='[]'::jsonb)
);
CREATE INDEX IF NOT EXISTS idx_message_reports_status ON message_reports(status,id DESC);
CREATE INDEX IF NOT EXISTS idx_message_reports_reporter_time ON message_reports(reporter_id,created_at DESC);
