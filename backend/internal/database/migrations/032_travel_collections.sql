-- Phase 3: additive, reuse canonical places, posts and existing Passport trips.
CREATE TABLE IF NOT EXISTS travel_collections (
    user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id uuid NOT NULL,
    title text NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    shared boolean NOT NULL DEFAULT false,
    PRIMARY KEY(user_id,id)
);
CREATE TABLE IF NOT EXISTS travel_collection_items (
    user_id bigint NOT NULL,
    collection_id uuid NOT NULL,
    id uuid NOT NULL,
    place_id text REFERENCES places(id) ON DELETE CASCADE,
    post_id bigint REFERENCES posts(id) ON DELETE CASCADE,
    PRIMARY KEY(user_id,collection_id,id),
    FOREIGN KEY(user_id,collection_id) REFERENCES travel_collections(user_id,id) ON DELETE CASCADE,
    CHECK (num_nonnulls(place_id,post_id)=1),
    UNIQUE(user_id,collection_id,place_id),
    UNIQUE(user_id,collection_id,post_id)
);
CREATE TABLE IF NOT EXISTS travel_trip_stages (
    user_id bigint NOT NULL,
    trip_id uuid NOT NULL,
    id uuid NOT NULL,
    day date NOT NULL,
    note text NOT NULL DEFAULT '' CHECK (char_length(note)<=2000),
    place_id text REFERENCES places(id) ON DELETE SET NULL,
    post_id bigint REFERENCES posts(id) ON DELETE SET NULL,
    PRIMARY KEY(user_id,trip_id,id),
    FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_travel_stage_day ON travel_trip_stages(user_id,trip_id,day,id);
