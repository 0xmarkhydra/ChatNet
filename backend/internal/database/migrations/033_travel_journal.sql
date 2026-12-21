CREATE TABLE IF NOT EXISTS travel_journal_notes (
 user_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 id uuid NOT NULL, day date NOT NULL, note text NOT NULL CHECK(char_length(note) BETWEEN 1 AND 2000),
 shared boolean NOT NULL DEFAULT false, PRIMARY KEY(user_id,id)
);
CREATE TABLE IF NOT EXISTS travel_trip_recaps (
 user_id bigint NOT NULL, trip_id uuid NOT NULL, post_id bigint NOT NULL UNIQUE REFERENCES posts(id) ON DELETE CASCADE,
 PRIMARY KEY(user_id,trip_id,post_id), FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE
);
ALTER TABLE travel_trip_stages ADD COLUMN IF NOT EXISTS photos jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE travel_trip_stages ADD COLUMN IF NOT EXISTS version bigint NOT NULL DEFAULT 1;
CREATE TABLE IF NOT EXISTS travel_trip_members (
 user_id bigint NOT NULL, trip_id uuid NOT NULL, member_id bigint NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 accepted boolean NOT NULL DEFAULT false, PRIMARY KEY(user_id,trip_id,member_id),
 FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE,
 CHECK(user_id<>member_id)
);
CREATE INDEX IF NOT EXISTS travel_member_inbox ON travel_trip_members(member_id,user_id,trip_id);
