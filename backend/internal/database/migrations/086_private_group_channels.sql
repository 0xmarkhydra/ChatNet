ALTER TABLE group_channels ADD COLUMN IF NOT EXISTS private BOOLEAN NOT NULL DEFAULT FALSE;
DROP INDEX IF EXISTS idx_group_channels_name;
CREATE UNIQUE INDEX IF NOT EXISTS idx_group_channels_name ON group_channels(conversation_id,lower(name)) WHERE NOT private;
CREATE TABLE IF NOT EXISTS group_channel_members (
 channel_id BIGINT NOT NULL,
 conversation_id BIGINT NOT NULL,
 user_id BIGINT NOT NULL,
 PRIMARY KEY(channel_id,user_id),
 FOREIGN KEY(channel_id,conversation_id) REFERENCES group_channels(id,conversation_id) ON DELETE CASCADE,
 FOREIGN KEY(conversation_id,user_id) REFERENCES conversation_members(conversation_id,user_id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_group_channel_members_room_user ON group_channel_members(conversation_id,user_id);
CREATE OR REPLACE FUNCTION chat_channel_visible(room_id BIGINT, topic_id BIGINT, viewer_id BIGINT, include_deleted BOOLEAN DEFAULT FALSE)
RETURNS BOOLEAN LANGUAGE sql STABLE AS $channel_visibility$
 SELECT COALESCE(topic_id,0)=0 OR EXISTS(
  SELECT 1 FROM group_channels gc
  JOIN conversation_members cm ON cm.conversation_id=gc.conversation_id AND cm.user_id=viewer_id
  WHERE gc.id=topic_id AND gc.conversation_id=room_id
   AND (include_deleted OR gc.deleted_at IS NULL)
   AND (NOT gc.private OR cm.role='owner' OR EXISTS(
    SELECT 1 FROM group_channel_members chosen WHERE chosen.channel_id=gc.id AND chosen.user_id=viewer_id))
 )
$channel_visibility$;
