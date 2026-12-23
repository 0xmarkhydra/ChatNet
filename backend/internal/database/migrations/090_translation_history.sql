CREATE TABLE IF NOT EXISTS translation_history_settings (
 user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
 enabled BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE TABLE IF NOT EXISTS translation_history (
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 id UUID NOT NULL,
 source_text TEXT NOT NULL,
 target_language TEXT NOT NULL,
 translated_text TEXT NOT NULL,
 favorite BOOLEAN NOT NULL DEFAULT FALSE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 PRIMARY KEY(user_id,id)
);
CREATE INDEX IF NOT EXISTS idx_translation_history_user_page ON translation_history(user_id,created_at DESC,id DESC);
CREATE INDEX IF NOT EXISTS idx_translation_history_expiry ON translation_history(created_at) WHERE NOT favorite;
