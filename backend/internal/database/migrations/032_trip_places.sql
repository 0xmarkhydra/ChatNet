-- Stops remain private to the owner, even when the trip summary is shared.
CREATE TABLE IF NOT EXISTS travel_trip_places (
    user_id BIGINT NOT NULL,
    trip_id UUID NOT NULL,
    place_id TEXT NOT NULL REFERENCES places(id) ON DELETE CASCADE,
    added_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, trip_id, place_id),
    FOREIGN KEY (user_id, trip_id) REFERENCES travel_trips(user_id, id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_trip_places_place ON travel_trip_places(place_id);
