-- Old checkout was a preview and never reserved stock. Keep that fact explicit.
ALTER TABLE market_orders ADD COLUMN IF NOT EXISTS inventory_reserved BOOLEAN NOT NULL DEFAULT FALSE;
ALTER TABLE market_orders ADD COLUMN IF NOT EXISTS tracking_code VARCHAR(120) NOT NULL DEFAULT '';
DO $market_order_status$
BEGIN
 IF EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='market_orders'::regclass AND conname='market_orders_status_check') THEN
  ALTER TABLE market_orders DROP CONSTRAINT market_orders_status_check;
 END IF;
END $market_order_status$;
UPDATE market_orders SET status='pending_confirmation' WHERE status='awaiting_payment_configuration';
ALTER TABLE market_orders ALTER COLUMN status SET DEFAULT 'pending_confirmation';
DO $market_order_status_v2$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='market_orders'::regclass AND conname='market_orders_status_v2_check') THEN
  ALTER TABLE market_orders ADD CONSTRAINT market_orders_status_v2_check CHECK(status IN ('pending_confirmation','confirmed','shipping','received','cancelled'));
 END IF;
END $market_order_status_v2$;
CREATE INDEX IF NOT EXISTS idx_market_orders_seller ON market_orders(seller_id,id DESC);
CREATE TABLE IF NOT EXISTS market_order_history (
 id BIGSERIAL PRIMARY KEY,
 order_id BIGINT NOT NULL REFERENCES market_orders(id) ON DELETE CASCADE,
 status VARCHAR(40) NOT NULL CHECK(status IN ('pending_confirmation','confirmed','shipping','received','cancelled')),
 actor_role TEXT CHECK(actor_role IN ('buyer','seller')),
 tracking_code VARCHAR(120) NOT NULL DEFAULT '',
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 UNIQUE(order_id,status)
);
INSERT INTO market_order_history(order_id,status,actor_role,created_at)
SELECT id,'pending_confirmation',NULL,created_at FROM market_orders
ON CONFLICT(order_id,status) DO NOTHING;
