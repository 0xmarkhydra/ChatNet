CREATE TABLE IF NOT EXISTS travel_documents (
    user_id BIGINT NOT NULL,
    trip_id UUID NOT NULL,
    id UUID NOT NULL,
    creator_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    kind TEXT NOT NULL CHECK (kind IN ('ticket','hotel','insurance','other')),
    name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
    event_at TIMESTAMPTZ,
    booking_code TEXT NOT NULL DEFAULT '' CHECK (char_length(booking_code)<=120),
    shared BOOLEAN NOT NULL DEFAULT FALSE,
    storage_ref TEXT NOT NULL DEFAULT '',
    file_name TEXT NOT NULL DEFAULT '',
    content_type TEXT NOT NULL DEFAULT '',
    size_bytes BIGINT NOT NULL DEFAULT 0 CHECK (size_bytes BETWEEN 0 AND 10485760),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY(user_id,trip_id,id),
    FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE,
    CHECK ((storage_ref='' AND file_name='' AND content_type='' AND size_bytes=0)
         OR (storage_ref<>'' AND file_name<>'' AND content_type IN ('application/pdf','image/jpeg','image/png') AND size_bytes>0))
);
CREATE INDEX IF NOT EXISTS idx_travel_documents_trip ON travel_documents(user_id,trip_id,updated_at DESC,id);

-- Queue reservations survive failed uploads and cascade deletes of trips/users.
CREATE TABLE IF NOT EXISTS travel_document_file_cleanup (
    storage_ref TEXT PRIMARY KEY,
    creator_id BIGINT NOT NULL,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_travel_document_cleanup_due ON travel_document_file_cleanup(next_attempt_at);

CREATE OR REPLACE FUNCTION queue_travel_document_cleanup() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF OLD.storage_ref = '' THEN RETURN NULL; END IF;
    IF TG_OP = 'UPDATE' THEN
        IF NEW.storage_ref IS NOT DISTINCT FROM OLD.storage_ref THEN RETURN NULL; END IF;
    END IF;
    INSERT INTO travel_document_file_cleanup(storage_ref,creator_id)
    VALUES(OLD.storage_ref,OLD.creator_id)
    ON CONFLICT(storage_ref) DO UPDATE SET next_attempt_at=NOW();
    RETURN NULL;
END;
$$;
DO $$ BEGIN
    IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='travel_document_cleanup_trigger' AND tgrelid='travel_documents'::regclass) THEN
        CREATE TRIGGER travel_document_cleanup_trigger AFTER DELETE OR UPDATE OF storage_ref ON travel_documents
        FOR EACH ROW EXECUTE FUNCTION queue_travel_document_cleanup();
    END IF;
END $$;
