ALTER TABLE notification_preferences ADD COLUMN IF NOT EXISTS order_activity BOOLEAN NOT NULL DEFAULT TRUE;

CREATE TABLE IF NOT EXISTS market_order_notifications (
    id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
    order_id BIGINT NOT NULL REFERENCES market_orders(id) ON DELETE CASCADE,
    recipient_role TEXT NOT NULL CHECK (recipient_role IN ('buyer','seller')),
    actor_role TEXT NOT NULL CHECK (actor_role IN ('buyer','seller')),
    status TEXT NOT NULL CHECK (status IN ('pending_confirmation','confirmed','shipping','received','cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    read_at TIMESTAMPTZ,
    dismissed_at TIMESTAMPTZ,
    UNIQUE (order_id,recipient_role,status)
);
