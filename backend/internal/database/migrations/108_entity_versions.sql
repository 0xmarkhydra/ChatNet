-- A constant default initializes existing rows without rewriting the table.
ALTER TABLE users ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1;
ALTER TABLE comments ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1;
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1;
ALTER TABLE messages ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1;
ALTER TABLE friend_connections ADD COLUMN IF NOT EXISTS version BIGINT NOT NULL DEFAULT 1;

CREATE OR REPLACE FUNCTION bump_entity_version() RETURNS trigger AS $version$
BEGIN
    -- Timestamp-only writes and attempts to set version do not change the object.
    IF (to_jsonb(NEW) - ARRAY['version', 'updated_at', 'profile_updated_at'])
       IS DISTINCT FROM (to_jsonb(OLD) - ARRAY['version', 'updated_at', 'profile_updated_at']) THEN
        NEW.version := OLD.version + 1;
    ELSE
        NEW.version := OLD.version;
    END IF;
    RETURN NEW;
END;
$version$ LANGUAGE plpgsql;

DO $triggers$
DECLARE
    table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY['users', 'posts', 'comments', 'conversations', 'messages', 'friend_connections'] LOOP
        -- Existing rows receive the constant default. Avoid a table scan under the DDL lock.
        IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid=table_name::regclass AND conname='entity_version_positive') THEN
            EXECUTE format('ALTER TABLE %I ADD CONSTRAINT entity_version_positive CHECK (version > 0) NOT VALID', table_name);
        END IF;
        IF NOT EXISTS (
            SELECT 1 FROM pg_trigger
            WHERE tgrelid = table_name::regclass AND tgname = 'entity_version_on_update'
        ) THEN
            EXECUTE format('CREATE TRIGGER entity_version_on_update BEFORE UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION bump_entity_version()', table_name);
        END IF;
    END LOOP;
END;
$triggers$;
