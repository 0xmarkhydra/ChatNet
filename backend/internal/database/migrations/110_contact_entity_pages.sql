ALTER TABLE friend_contact_metadata ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1 CHECK (version > 0);
DO $trigger$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='friend_contact_metadata'::regclass AND tgname='entity_version_on_update') THEN
        CREATE TRIGGER entity_version_on_update BEFORE UPDATE ON friend_contact_metadata
        FOR EACH ROW EXECUTE FUNCTION bump_entity_version();
    END IF;
END;
$trigger$;
CREATE INDEX IF NOT EXISTS idx_friend_connections_low_page ON friend_connections(user_low,status,created_at DESC,user_high DESC);
CREATE INDEX IF NOT EXISTS idx_friend_connections_high_page ON friend_connections(user_high,status,created_at DESC,user_low DESC);
