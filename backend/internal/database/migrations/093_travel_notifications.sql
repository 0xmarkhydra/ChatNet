ALTER TABLE notification_preferences ADD COLUMN IF NOT EXISTS travel_activity BOOLEAN NOT NULL DEFAULT TRUE;

CREATE TABLE IF NOT EXISTS travel_notifications (
    id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
    trip_owner_id BIGINT NOT NULL,
    trip_id UUID NOT NULL,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    actor_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('travel_invite','travel_accepted','travel_stage_changed')),
    stage_day DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    read_at TIMESTAMPTZ,
    dismissed_at TIMESTAMPTZ,
    FOREIGN KEY(trip_owner_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE,
    CHECK(user_id<>actor_id),
    CHECK ((kind='travel_stage_changed')=(stage_day IS NOT NULL))
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_travel_notification_invite ON travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind) WHERE kind IN ('travel_invite','travel_accepted');
CREATE INDEX IF NOT EXISTS idx_travel_notification_dedup ON travel_notifications(trip_owner_id,trip_id,actor_id,stage_day,created_at DESC) WHERE kind='travel_stage_changed';
