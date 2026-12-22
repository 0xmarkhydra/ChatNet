ALTER TABLE travel_journal_notes
    ADD COLUMN IF NOT EXISTS photos JSONB NOT NULL DEFAULT '[]'::jsonb
    CHECK (jsonb_typeof(photos) = 'array' AND jsonb_array_length(photos) <= 4);
