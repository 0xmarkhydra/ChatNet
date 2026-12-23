CREATE TABLE IF NOT EXISTS story_hidden_viewers (
 owner_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 viewer_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 PRIMARY KEY(owner_id,viewer_id),
 CHECK(owner_id<>viewer_id)
);
CREATE INDEX IF NOT EXISTS idx_story_hidden_viewers_viewer ON story_hidden_viewers(viewer_id);
-- Shared across feed and chat. The owner can always read their own story.
CREATE OR REPLACE FUNCTION story_viewer_allowed(p_owner BIGINT,p_viewer BIGINT)
RETURNS BOOLEAN LANGUAGE SQL STABLE AS $$
 SELECT EXISTS(SELECT 1 FROM users WHERE id=p_viewer) AND
 (p_owner=p_viewer OR (
 NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
  (b.blocker_id=p_viewer AND b.blocked_id=p_owner) OR (b.blocker_id=p_owner AND b.blocked_id=p_viewer))
 AND NOT EXISTS(SELECT 1 FROM story_hidden_viewers h WHERE h.owner_id=p_owner AND h.viewer_id=p_viewer)
 ))
$$;
