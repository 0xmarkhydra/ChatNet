CREATE TABLE IF NOT EXISTS travel_expense_settlements (
 user_id BIGINT NOT NULL,
 trip_id UUID NOT NULL,
 id UUID NOT NULL,
 sender_id BIGINT NOT NULL CHECK(sender_id>0),
 recipient_id BIGINT NOT NULL CHECK(recipient_id>0),
 currency TEXT NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 amount_minor BIGINT NOT NULL CHECK(amount_minor>0 AND amount_minor<=9007199254740991),
 status TEXT NOT NULL DEFAULT 'sent' CHECK(status IN ('sent','confirmed','cancelled')),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 confirmed_at TIMESTAMPTZ,
 cancelled_at TIMESTAMPTZ,
 cancelled_by BIGINT,
 PRIMARY KEY(user_id,trip_id,id),
 FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE,
 CHECK(sender_id<>recipient_id)
);
CREATE INDEX IF NOT EXISTS idx_travel_settlements_status ON travel_expense_settlements(user_id,trip_id,status,currency);
