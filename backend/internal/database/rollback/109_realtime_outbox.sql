-- Stop the outbox worker and drain pending events before rollback.
DROP TRIGGER IF EXISTS realtime_outbox_change ON messages;
DROP TRIGGER IF EXISTS realtime_outbox_change ON friend_connections;
DROP TRIGGER IF EXISTS realtime_outbox_change ON user_blocks;
DROP TRIGGER IF EXISTS realtime_outbox_change ON conversation_members;
DROP FUNCTION IF EXISTS enqueue_realtime_change();
DROP TABLE IF EXISTS realtime_outbox;
