CREATE TABLE IF NOT EXISTS travel_packing_items (
    trip_owner_id BIGINT NOT NULL,
    trip_id UUID NOT NULL,
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id UUID NOT NULL,
    name TEXT NOT NULL CHECK(char_length(name) BETWEEN 1 AND 120),
    packed BOOLEAN NOT NULL DEFAULT FALSE,
    position INTEGER NOT NULL CHECK(position>=0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY(trip_owner_id,trip_id,user_id,id),
    FOREIGN KEY(trip_owner_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_travel_packing_order ON travel_packing_items(trip_owner_id,trip_id,user_id,position,id);
