ALTER TABLE travel_journal_notes
    ADD COLUMN IF NOT EXISTS title TEXT CHECK (title IS NULL OR char_length(title) BETWEEN 1 AND 160),
    ADD COLUMN IF NOT EXISTS trip_owner_id BIGINT,
    ADD COLUMN IF NOT EXISTS trip_id UUID;

DO $journal_trip$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='travel_journal_notes'::regclass AND conname='travel_journal_trip_fk') THEN
        ALTER TABLE travel_journal_notes ADD CONSTRAINT travel_journal_trip_fk
            FOREIGN KEY (trip_owner_id,trip_id) REFERENCES travel_trips(user_id,id) MATCH FULL ON DELETE SET NULL;
    END IF;
END $journal_trip$;

-- Detached notes must not become publicly visible through the legacy shared flag.
CREATE OR REPLACE FUNCTION travel_journal_detach_private() RETURNS trigger LANGUAGE plpgsql AS $journal_detach$
BEGIN
    IF OLD.trip_id IS NOT NULL AND NEW.trip_id IS NULL THEN
        NEW.shared := FALSE;
        NEW.updated_at := GREATEST(NEW.updated_at,OLD.updated_at+INTERVAL '1 microsecond',clock_timestamp());
    END IF;
    RETURN NEW;
END $journal_detach$;

DO $journal_trigger$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid='travel_journal_notes'::regclass AND tgname='travel_journal_detach_private') THEN
        CREATE TRIGGER travel_journal_detach_private BEFORE UPDATE OF trip_id ON travel_journal_notes
            FOR EACH ROW EXECUTE FUNCTION travel_journal_detach_private();
    END IF;
END $journal_trigger$;
