ALTER TABLE social_events ADD COLUMN IF NOT EXISTS visibility TEXT NOT NULL DEFAULT 'public' CHECK (visibility IN ('public','private'));
CREATE TABLE IF NOT EXISTS event_invitees (
    event_id BIGINT NOT NULL REFERENCES social_events(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    PRIMARY KEY (event_id, user_id)
);
