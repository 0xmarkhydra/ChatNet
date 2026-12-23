ALTER TABLE travel_collections ADD COLUMN IF NOT EXISTS visibility_scope TEXT CHECK(visibility_scope IN ('private','friends','group'));
ALTER TABLE travel_collections ADD COLUMN IF NOT EXISTS shared_group_id BIGINT REFERENCES conversations(id) ON DELETE SET NULL;
DO $collection_scope$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='travel_collections'::regclass AND conname='travel_collection_scope_check') THEN
  ALTER TABLE travel_collections ADD CONSTRAINT travel_collection_scope_check CHECK(
   (visibility_scope IS NULL OR NOT shared) AND
   (shared_group_id IS NULL OR visibility_scope IS NOT DISTINCT FROM 'group'));
 END IF;
END $collection_scope$;
CREATE INDEX IF NOT EXISTS idx_travel_collections_shared_group ON travel_collections(shared_group_id,id) WHERE visibility_scope='group';
CREATE INDEX IF NOT EXISTS idx_travel_collections_friends ON travel_collections(user_id,id) WHERE visibility_scope='friends';
