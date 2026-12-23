-- Keep the legacy row and option_index for single-choice clients.
ALTER TABLE group_activities ADD COLUMN IF NOT EXISTS poll_multiple_choice BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE group_activities ADD COLUMN IF NOT EXISTS poll_anonymous BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE group_activities ADD COLUMN IF NOT EXISTS poll_closes_at TIMESTAMPTZ;
ALTER TABLE group_activities ADD COLUMN IF NOT EXISTS poll_closed_at TIMESTAMPTZ;
ALTER TABLE group_activity_votes ADD COLUMN IF NOT EXISTS option_indices INTEGER[];
