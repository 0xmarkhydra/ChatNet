-- Account preferences only; consent remains a per-call Redis key.
CREATE TABLE IF NOT EXISTS call_translation_settings (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    auto_start BOOLEAN NOT NULL DEFAULT FALSE,
    spoken_language TEXT NOT NULL DEFAULT 'vi',
    target_language TEXT NOT NULL DEFAULT 'ja',
    ducking_db INTEGER NOT NULL DEFAULT 14 CHECK (ducking_db BETWEEN 0 AND 30),
    bilingual_subtitles BOOLEAN NOT NULL DEFAULT TRUE,
    noise_cancellation BOOLEAN NOT NULL DEFAULT TRUE,
    audio_output TEXT NOT NULL DEFAULT 'auto' CHECK (audio_output IN ('auto','speaker','earpiece','bluetooth')),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
