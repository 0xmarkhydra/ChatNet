-- Run only after all readers of entity versions have been rolled back.
DROP TRIGGER IF EXISTS entity_version_on_update ON users;
DROP TRIGGER IF EXISTS entity_version_on_update ON posts;
DROP TRIGGER IF EXISTS entity_version_on_update ON comments;
DROP TRIGGER IF EXISTS entity_version_on_update ON conversations;
DROP TRIGGER IF EXISTS entity_version_on_update ON messages;
DROP TRIGGER IF EXISTS entity_version_on_update ON friend_connections;
DROP FUNCTION IF EXISTS bump_entity_version();
ALTER TABLE users DROP COLUMN IF EXISTS version;
ALTER TABLE posts DROP COLUMN IF EXISTS version;
ALTER TABLE comments DROP COLUMN IF EXISTS version;
ALTER TABLE conversations DROP COLUMN IF EXISTS version;
ALTER TABLE messages DROP COLUMN IF EXISTS version;
ALTER TABLE friend_connections DROP COLUMN IF EXISTS version;
