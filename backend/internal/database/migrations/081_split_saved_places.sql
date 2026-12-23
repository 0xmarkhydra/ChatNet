-- 031 and 041 reused one table name for different contracts. Preserve the
-- existing table in place if it is the catalogue; rename the full 041 table
-- (including ids, constraints, sequence ownership and data) if it is custom.
DO $split_saved_places$
DECLARE
 has_catalog BOOLEAN;
 has_custom BOOLEAN;
BEGIN
 IF to_regclass('saved_places') IS NOT NULL THEN
  SELECT EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='saved_places'::regclass AND attname='place_id' AND NOT attisdropped),
         EXISTS(SELECT 1 FROM pg_attribute WHERE attrelid='saved_places'::regclass AND attname='place_key' AND NOT attisdropped)
  INTO has_catalog,has_custom;
  IF has_custom AND NOT has_catalog THEN
   IF to_regclass('saved_custom_places') IS NOT NULL THEN
    RAISE EXCEPTION 'both legacy custom saved_places and saved_custom_places exist; manual reconciliation required';
   END IF;
   IF (SELECT count(*) FROM pg_attribute WHERE attrelid='saved_places'::regclass AND NOT attisdropped AND
       attname IN ('id','user_id','place_key','name','category','address','note','lat','lng','created_at'))<>10 THEN
    RAISE EXCEPTION 'unexpected legacy custom saved_places columns';
   END IF;
   ALTER TABLE saved_places RENAME TO saved_custom_places;
   IF EXISTS(SELECT 1 FROM pg_index WHERE indexrelid=to_regclass('idx_saved_places_user') AND indrelid='saved_custom_places'::regclass) THEN
    ALTER INDEX idx_saved_places_user RENAME TO idx_saved_custom_places_user;
   END IF;
  ELSIF NOT has_catalog OR has_custom THEN
   RAISE EXCEPTION 'unknown or mixed saved_places schema; manual reconciliation required';
  END IF;
 END IF;
END $split_saved_places$;
CREATE TABLE IF NOT EXISTS saved_places (
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 place_id TEXT NOT NULL REFERENCES places(id) ON DELETE CASCADE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 CONSTRAINT saved_places_catalog_pkey PRIMARY KEY(user_id,place_id)
);
CREATE INDEX IF NOT EXISTS idx_saved_places_user ON saved_places(user_id,created_at DESC);
CREATE TABLE IF NOT EXISTS saved_custom_places (
 id BIGSERIAL PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 place_key TEXT NOT NULL,
 name TEXT NOT NULL CHECK(char_length(name) BETWEEN 1 AND 160),
 category TEXT NOT NULL DEFAULT 'other' CHECK(category IN ('food','cafe','hotel','attraction','shop','other')),
 address TEXT NOT NULL DEFAULT '',
 note TEXT NOT NULL DEFAULT '',
 lat DOUBLE PRECISION,
 lng DOUBLE PRECISION,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 UNIQUE(user_id,place_key)
);
CREATE INDEX IF NOT EXISTS idx_saved_custom_places_user ON saved_custom_places(user_id,created_at DESC);
