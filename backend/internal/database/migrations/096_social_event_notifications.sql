ALTER TABLE social_events ADD COLUMN IF NOT EXISTS reminder_version BIGINT NOT NULL DEFAULT 1;
CREATE TABLE IF NOT EXISTS social_event_notifications (
    id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
    event_id BIGINT NOT NULL REFERENCES social_events(id) ON DELETE CASCADE,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('event_reminder','event_changed','event_cancelled')),
    reminder_version BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    read_at TIMESTAMPTZ,
    dismissed_at TIMESTAMPTZ,
    CHECK ((kind='event_reminder') = (reminder_version IS NOT NULL)),
    UNIQUE (event_id,user_id,kind,reminder_version)
);
