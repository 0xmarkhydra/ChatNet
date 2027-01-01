-- Restore migration 111 function semantics without deleting journal or outbox data.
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
