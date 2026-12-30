-- Stop the outbox worker and drain contact.changed events before rollback.
DROP TRIGGER IF EXISTS contact_sync_change ON users;
DROP TRIGGER IF EXISTS contact_sync_change ON friend_connections;
DROP TRIGGER IF EXISTS contact_sync_change ON user_blocks;
DROP TRIGGER IF EXISTS contact_sync_change ON friend_contact_metadata;
DROP FUNCTION IF EXISTS track_contact_change();
DROP FUNCTION IF EXISTS enqueue_contact_changes(bigint[], bigint[], boolean);
ALTER TABLE realtime_outbox DROP COLUMN IF EXISTS contact_changes;
DROP TABLE IF EXISTS contact_sync_changes;
DROP TABLE IF EXISTS contact_sync_heads;
