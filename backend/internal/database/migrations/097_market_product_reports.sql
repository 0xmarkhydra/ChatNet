-- Keep product reports separate from feed_reports because migration 085
-- replays its original target_type CHECK on every Migrate.
ALTER TABLE market_products ADD COLUMN IF NOT EXISTS moderation_removed_at TIMESTAMPTZ;
CREATE TABLE IF NOT EXISTS market_product_reports (
 id BIGINT PRIMARY KEY DEFAULT nextval('feed_reports_id_seq'),
 reporter_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 reported_seller_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
 target_id BIGINT NOT NULL,
 reason TEXT NOT NULL CHECK(char_length(reason) BETWEEN 5 AND 500),
 product_snapshot JSONB NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','dismissed','removed')),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 reviewed_by BIGINT REFERENCES users(id) ON DELETE SET NULL,
 reviewed_at TIMESTAMPTZ,
 UNIQUE(reporter_id,target_id),
 CHECK(reporter_id<>reported_seller_id)
);
CREATE INDEX IF NOT EXISTS idx_market_product_reports_status ON market_product_reports(status,id DESC);
ALTER TABLE moderation_decisions DROP CONSTRAINT IF EXISTS moderation_decisions_target_type_check;
ALTER TABLE moderation_decisions ADD CONSTRAINT moderation_decisions_target_type_check CHECK(target_type IN ('post','comment','story','place_review','product'));
