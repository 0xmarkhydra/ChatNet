-- Existing groups preserve the previous @all behavior.
ALTER TABLE group_settings
 ADD COLUMN IF NOT EXISTS who_can_mention_all TEXT NOT NULL DEFAULT 'everyone' CHECK (who_can_mention_all IN ('everyone','admins','owner'));
