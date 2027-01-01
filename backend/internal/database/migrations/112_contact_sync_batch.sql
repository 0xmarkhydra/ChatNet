-- Group revisions per owner; preserve the migration 111 contract and ordering.
-- Prune in a separate statement so the inserted journal rows are visible.
CREATE OR REPLACE FUNCTION enqueue_contact_changes(owners bigint[], contacts bigint[], membership_change boolean)
RETURNS void LANGUAGE plpgsql AS $candidate$
DECLARE
    audience bigint[];
    changes jsonb;
BEGIN
    WITH pairs AS (
        SELECT p.owner_id, p.contact_id,
               row_number() OVER (PARTITION BY p.owner_id ORDER BY p.contact_id) AS ordinal
        FROM unnest(owners, contacts) p(owner_id, contact_id)
        JOIN users u ON u.id=p.owner_id
    ), increments AS (
        SELECT owner_id, count(*) AS amount FROM pairs GROUP BY owner_id
    ), heads AS (
        INSERT INTO contact_sync_heads(owner_id, revision)
        SELECT owner_id, amount FROM increments ORDER BY owner_id
        ON CONFLICT(owner_id) DO UPDATE SET revision=contact_sync_heads.revision+EXCLUDED.revision
        RETURNING owner_id, revision
    ), journal AS (
        INSERT INTO contact_sync_changes(owner_id, revision, contact_id, membership)
        SELECT p.owner_id, h.revision-i.amount+p.ordinal, p.contact_id, membership_change
        FROM pairs p JOIN increments i USING(owner_id) JOIN heads h USING(owner_id)
        RETURNING owner_id, revision, contact_id
    )
    SELECT array_agg(owner_id ORDER BY owner_id, revision),
           jsonb_agg(jsonb_build_object('ownerId', owner_id, 'contactId', contact_id, 'revision', revision) ORDER BY owner_id,revision)
    INTO audience, changes FROM journal;
    DELETE FROM contact_sync_changes c USING contact_sync_heads h
    WHERE c.owner_id=h.owner_id AND h.owner_id=ANY(owners)
      AND c.revision<=h.revision-10000;
    IF cardinality(audience)>0 THEN
        INSERT INTO realtime_outbox(event_type, recipients, contact_changes) VALUES('contact.changed',audience,changes);
    END IF;
END;
$candidate$;
