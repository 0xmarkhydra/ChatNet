-- Additive: the badge a traveller pins on their passport hero and profile.
-- Badge ids are validated by the feed service; the column only bounds size.
ALTER TABLE travel_passport_settings ADD COLUMN IF NOT EXISTS pinned_badge TEXT
    CHECK (pinned_badge IS NULL OR char_length(pinned_badge) BETWEEN 1 AND 40);
