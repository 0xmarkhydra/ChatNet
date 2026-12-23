CREATE TABLE IF NOT EXISTS saved_collections (
 id BIGSERIAL PRIMARY KEY,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 name TEXT NOT NULL CHECK(char_length(name) BETWEEN 1 AND 60),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 UNIQUE(id,user_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS idx_saved_collections_name ON saved_collections(user_id,lower(name));
CREATE TABLE IF NOT EXISTS saved_collection_items (
 collection_id BIGINT NOT NULL,
 user_id BIGINT NOT NULL,
 post_id BIGINT NOT NULL,
 PRIMARY KEY(collection_id,post_id),
 FOREIGN KEY(collection_id,user_id) REFERENCES saved_collections(id,user_id) ON DELETE CASCADE,
 FOREIGN KEY(post_id,user_id) REFERENCES saved_posts(post_id,user_id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_saved_collection_items_saved ON saved_collection_items(post_id,user_id);
