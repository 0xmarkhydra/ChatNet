-- Roll back before migration 108.
DROP INDEX IF EXISTS idx_friend_connections_low_page;
DROP INDEX IF EXISTS idx_friend_connections_high_page;
DROP TRIGGER IF EXISTS entity_version_on_update ON friend_contact_metadata;
ALTER TABLE friend_contact_metadata DROP COLUMN IF EXISTS version;
