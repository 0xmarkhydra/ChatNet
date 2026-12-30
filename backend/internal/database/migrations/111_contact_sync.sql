-- Per-viewer revisions serialize changes in commit order. The journal contains IDs only.
CREATE TABLE IF NOT EXISTS contact_sync_heads (
    owner_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    revision BIGINT NOT NULL CHECK (revision > 0)
);
CREATE TABLE IF NOT EXISTS contact_sync_changes (
    owner_id BIGINT NOT NULL REFERENCES contact_sync_heads(owner_id) ON DELETE CASCADE,
    revision BIGINT NOT NULL,
    contact_id BIGINT NOT NULL,
    membership BOOLEAN NOT NULL,
    PRIMARY KEY (owner_id, revision)
);
ALTER TABLE realtime_outbox ADD COLUMN IF NOT EXISTS contact_changes JSONB;

CREATE OR REPLACE FUNCTION enqueue_contact_changes(owners BIGINT[], contacts BIGINT[], membership_change BOOLEAN)
RETURNS void AS $sync$
DECLARE
    pair RECORD;
    rev BIGINT;
    audience BIGINT[] := ARRAY[]::bigint[];
    changes JSONB := '[]'::jsonb;
BEGIN
    -- Lock owners in a stable order when a change affects multiple accounts.
    FOR pair IN SELECT * FROM unnest(owners, contacts) AS p(owner_id, contact_id) ORDER BY owner_id, contact_id LOOP
        IF NOT EXISTS (SELECT 1 FROM users WHERE id=pair.owner_id) THEN CONTINUE; END IF;
        INSERT INTO contact_sync_heads(owner_id, revision) VALUES(pair.owner_id, 1)
        ON CONFLICT(owner_id) DO UPDATE SET revision=contact_sync_heads.revision+1
        RETURNING revision INTO rev;
        INSERT INTO contact_sync_changes(owner_id, revision, contact_id, membership)
        VALUES(pair.owner_id, rev, pair.contact_id, membership_change);
        DELETE FROM contact_sync_changes WHERE owner_id=pair.owner_id AND revision <= rev-10000;
        audience := array_append(audience, pair.owner_id);
        changes := changes || jsonb_build_array(jsonb_build_object('ownerId', pair.owner_id, 'contactId', pair.contact_id, 'revision', rev));
    END LOOP;
    IF cardinality(audience) > 0 THEN
        INSERT INTO realtime_outbox(event_type, recipients, contact_changes) VALUES('contact.changed', audience, changes);
    END IF;
END;
$sync$ LANGUAGE plpgsql;

CREATE OR REPLACE FUNCTION track_contact_change() RETURNS trigger AS $track$
DECLARE
    a BIGINT;
    b BIGINT;
    owners BIGINT[];
    contacts BIGINT[];
BEGIN
    IF TG_TABLE_NAME = 'friend_connections' THEN
        IF TG_OP = 'UPDATE' AND NEW.status IS NOT DISTINCT FROM OLD.status
           AND NEW.created_at IS NOT DISTINCT FROM OLD.created_at THEN RETURN NEW; END IF;
        IF TG_OP = 'DELETE' THEN
            IF OLD.status <> 'accepted' THEN RETURN OLD; END IF;
            a := OLD.user_low; b := OLD.user_high;
        ELSE
            IF NEW.status <> 'accepted' AND (TG_OP <> 'UPDATE' OR OLD.status <> 'accepted') THEN RETURN NEW; END IF;
            a := NEW.user_low; b := NEW.user_high;
        END IF;
    ELSIF TG_TABLE_NAME = 'user_blocks' THEN
        IF TG_OP = 'UPDATE' THEN RETURN NEW; END IF;
        IF TG_OP = 'DELETE' THEN a := OLD.blocker_id; b := OLD.blocked_id;
        ELSE a := NEW.blocker_id; b := NEW.blocked_id; END IF;
        IF NOT EXISTS (SELECT 1 FROM friend_connections WHERE user_low=LEAST(a,b)
                       AND user_high=GREATEST(a,b) AND status='accepted') THEN
            IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
        END IF;
    ELSIF TG_TABLE_NAME = 'friend_contact_metadata' THEN
        IF TG_OP = 'UPDATE' AND (NEW.nickname, NEW.note, NEW.favorite) IS NOT DISTINCT FROM
           (OLD.nickname, OLD.note, OLD.favorite) THEN RETURN NEW; END IF;
        IF TG_OP = 'DELETE' THEN a := OLD.owner_id; b := OLD.contact_id;
        ELSE a := NEW.owner_id; b := NEW.contact_id; END IF;
        PERFORM enqueue_contact_changes(ARRAY[a], ARRAY[b], FALSE);
        IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
    ELSIF TG_TABLE_NAME = 'users' THEN
        IF (NEW.username, NEW.display_name, NEW.bio, NEW.city, NEW.workplace, NEW.school, NEW.avatar_ref, NEW.cover_ref, NEW.show_online_status)
           IS NOT DISTINCT FROM (OLD.username, OLD.display_name, OLD.bio, OLD.city, OLD.workplace, OLD.school, OLD.avatar_ref, OLD.cover_ref, OLD.show_online_status) THEN RETURN NEW; END IF;
        SELECT array_agg(peer ORDER BY peer), array_agg(NEW.id ORDER BY peer) INTO owners, contacts FROM (
            SELECT user_high AS peer FROM friend_connections WHERE user_low=NEW.id AND status='accepted'
            UNION ALL SELECT user_low AS peer FROM friend_connections WHERE user_high=NEW.id AND status='accepted'
        ) friends;
        PERFORM enqueue_contact_changes(owners, contacts, FALSE);
        RETURN NEW;
    END IF;
    PERFORM enqueue_contact_changes(ARRAY[a,b], ARRAY[b,a], TRUE);
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$track$ LANGUAGE plpgsql;

DO $triggers$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY['friend_connections','user_blocks','friend_contact_metadata'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=table_name::regclass AND tgname='contact_sync_change') THEN
            EXECUTE format('CREATE TRIGGER contact_sync_change AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION track_contact_change()', table_name);
        END IF;
    END LOOP;
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='users'::regclass AND tgname='contact_sync_change') THEN
        CREATE TRIGGER contact_sync_change AFTER UPDATE ON users FOR EACH ROW EXECUTE FUNCTION track_contact_change();
    END IF;
END;
$triggers$;
