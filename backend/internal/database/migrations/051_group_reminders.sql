-- Mark historical overdue reminders only when the dispatch column is first added.
ALTER TABLE group_activities ADD COLUMN IF NOT EXISTS remind_before_minutes INTEGER NOT NULL DEFAULT 0
 CHECK (remind_before_minutes IN (0,10,30,60,1440));
ALTER TABLE group_activities ADD COLUMN IF NOT EXISTS reminder_cancelled_at TIMESTAMPTZ;
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='group_activities'::regclass
   AND attname='reminder_notified_at' AND NOT attisdropped) THEN
   ALTER TABLE group_activities ADD COLUMN reminder_notified_at TIMESTAMPTZ;
   UPDATE group_activities SET reminder_notified_at=NOW()
   WHERE kind='reminder' AND scheduled_at<=NOW();
 END IF;
END $$;
CREATE INDEX IF NOT EXISTS idx_group_reminders_pending ON group_activities(conversation_id,scheduled_at)
 WHERE kind='reminder' AND reminder_notified_at IS NULL AND reminder_cancelled_at IS NULL;
