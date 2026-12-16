DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_constraint
        WHERE conrelid = 'feed_reports'::regclass
          AND conname = 'feed_reports_target_kind_check'
    ) THEN
        ALTER TABLE feed_reports
            DROP CONSTRAINT IF EXISTS feed_reports_target_type_check,
            ADD CONSTRAINT feed_reports_target_kind_check
                CHECK (target_type IN ('post','comment','story','community'));
    END IF;
END $$;
