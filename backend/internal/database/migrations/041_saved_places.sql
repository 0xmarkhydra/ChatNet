-- Additive migration for Saved Places collections (FigCraft DC-04).
CREATE TABLE IF NOT EXISTS saved_places (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    place_key TEXT NOT NULL,
    name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 160),
    category TEXT NOT NULL DEFAULT 'other' CHECK (category IN ('food','cafe','hotel','attraction','shop','other')),
    address TEXT NOT NULL DEFAULT '',
    note TEXT NOT NULL DEFAULT '',
    lat DOUBLE PRECISION,
    lng DOUBLE PRECISION,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (user_id, place_key)
);

CREATE INDEX IF NOT EXISTS idx_saved_places_user ON saved_places(user_id, created_at DESC);
