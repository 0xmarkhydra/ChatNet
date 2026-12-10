-- Additive migration; the existing post/location API is unchanged.
CREATE TABLE IF NOT EXISTS travel_passport_settings (
    user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    visibility TEXT NOT NULL DEFAULT 'counts' CHECK (visibility IN ('private','counts','details'))
);

CREATE TABLE IF NOT EXISTS travel_trips (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id UUID NOT NULL,
    title TEXT NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    destination TEXT NOT NULL CHECK (char_length(destination) BETWEEN 1 AND 160),
    start_date DATE NOT NULL,
    end_date DATE NOT NULL CHECK (end_date >= start_date),
    shared BOOLEAN NOT NULL DEFAULT FALSE,
    current_trip BOOLEAN NOT NULL DEFAULT FALSE,
    looking_for_companion BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, id)
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_travel_one_current_trip ON travel_trips(user_id) WHERE current_trip;
CREATE INDEX IF NOT EXISTS idx_travel_trips_shared ON travel_trips(user_id, created_at DESC, id) WHERE shared;
CREATE INDEX IF NOT EXISTS idx_travel_post_evidence ON posts(user_id, id DESC)
    WHERE visibility='public' AND community_id IS NULL AND repost_of IS NULL
    AND (publish_location IS NOT NULL OR content LIKE '📍 %');
