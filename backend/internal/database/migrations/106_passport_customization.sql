-- Additive migration: per-user digital passport design, foil, tagline, and sticker placements.
ALTER TABLE travel_passport_settings
    ADD COLUMN IF NOT EXISTS appearance_json JSONB;
