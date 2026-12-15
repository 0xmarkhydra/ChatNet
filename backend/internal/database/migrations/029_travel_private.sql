-- Private journey content is never included in public passport summaries.
CREATE TABLE IF NOT EXISTS travel_import_receipts (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id UUID NOT NULL,
    payload_hash BYTEA NOT NULL CHECK (octet_length(payload_hash) = 32),
    PRIMARY KEY (user_id, id)
);

CREATE TABLE IF NOT EXISTS travel_notes (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id UUID NOT NULL,
    content TEXT NOT NULL CHECK (char_length(btrim(content)) BETWEEN 1 AND 2000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, id)
);
CREATE INDEX IF NOT EXISTS idx_travel_notes_page ON travel_notes(user_id, created_at DESC, id DESC);

CREATE TABLE IF NOT EXISTS travel_wishes (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    code TEXT NOT NULL CHECK (code ~ '^[A-Z]{2}$' OR code ~ '^[0-9]{2}$'),
    PRIMARY KEY (user_id, code)
);
