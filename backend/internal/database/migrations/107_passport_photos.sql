-- Additive migration: per-user photo slots (up to 4) for the digital passport memories page.
ALTER TABLE travel_passport_settings
    ADD COLUMN IF NOT EXISTS photos_json JSONB NOT NULL DEFAULT '[]'::jsonb;
