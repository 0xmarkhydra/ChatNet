ALTER TABLE posts ADD COLUMN IF NOT EXISTS comments_enabled BOOLEAN NOT NULL DEFAULT TRUE;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS archived_at TIMESTAMPTZ;
CREATE TABLE IF NOT EXISTS post_views (
 post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
 viewer_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 view_day DATE NOT NULL,
 source TEXT NOT NULL CHECK(source IN ('friends_following','travel_community','search_share')),
 PRIMARY KEY(post_id,viewer_id,view_day)
);
CREATE INDEX IF NOT EXISTS idx_post_views_day ON post_views(post_id,view_day);
CREATE INDEX IF NOT EXISTS idx_post_views_viewer ON post_views(viewer_id);
CREATE INDEX IF NOT EXISTS idx_posts_author_archive ON posts(user_id,id DESC) WHERE archived_at IS NOT NULL;
