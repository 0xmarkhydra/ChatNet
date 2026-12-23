ALTER TABLE users ADD COLUMN IF NOT EXISTS market_introduction TEXT NOT NULL DEFAULT '' CHECK(char_length(market_introduction)<=1000);
CREATE TABLE IF NOT EXISTS market_order_reviews (
 order_id BIGINT PRIMARY KEY REFERENCES market_orders(id) ON DELETE CASCADE,
 rating SMALLINT NOT NULL CHECK(rating BETWEEN 1 AND 5),
 comment TEXT NOT NULL DEFAULT '' CHECK(char_length(comment)<=1000),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_market_orders_received_seller ON market_orders(seller_id,id DESC) WHERE status='received';
