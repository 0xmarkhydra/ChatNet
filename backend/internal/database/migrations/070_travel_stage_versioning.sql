ALTER TABLE travel_trip_members ADD COLUMN IF NOT EXISTS can_edit_stages BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE travel_trip_stages ADD COLUMN IF NOT EXISTS updated_by BIGINT REFERENCES users(id) ON DELETE SET NULL;
ALTER TABLE travel_trip_stages ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ;
ALTER TABLE travel_trip_stages ADD COLUMN IF NOT EXISTS position INTEGER NOT NULL DEFAULT 0 CHECK(position>=0);
ALTER TABLE travel_trip_stages ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS idx_travel_stage_position ON travel_trip_stages(user_id,trip_id,position,id) WHERE deleted_at IS NULL;
