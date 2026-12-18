-- Personal album entries have no post, trip membership or passport visibility.
CREATE TABLE IF NOT EXISTS travel_memories (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id UUID NOT NULL,
    place TEXT NOT NULL CHECK (char_length(btrim(place)) BETWEEN 1 AND 120),
    media JSONB NOT NULL CHECK (media->>'kind' IN ('image','video') AND NOT (media ? 'url')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, id)
);
CREATE INDEX IF NOT EXISTS idx_travel_memories_page ON travel_memories(user_id, created_at DESC, id DESC);
