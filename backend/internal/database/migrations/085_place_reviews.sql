CREATE TABLE IF NOT EXISTS place_reviews (
 id BIGSERIAL PRIMARY KEY,
 place_id TEXT NOT NULL REFERENCES places(id) ON DELETE CASCADE,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 rating SMALLINT NOT NULL CHECK(rating BETWEEN 1 AND 5),
 comment TEXT NOT NULL DEFAULT '' CHECK(char_length(comment)<=1000),
 original_language VARCHAR(2) NOT NULL DEFAULT '',
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 removed_at TIMESTAMPTZ,
 UNIQUE(place_id,user_id)
);
CREATE INDEX IF NOT EXISTS idx_place_reviews_visible ON place_reviews(place_id,id DESC) WHERE removed_at IS NULL;
-- Keep the earlier migration's constraint name so replay does not restore its narrower list.
ALTER TABLE feed_reports DROP CONSTRAINT IF EXISTS feed_reports_target_kind_check;
ALTER TABLE feed_reports ADD CONSTRAINT feed_reports_target_kind_check CHECK(target_type IN ('post','comment','story','community','place_review','travel_entry','travel_reply'));
