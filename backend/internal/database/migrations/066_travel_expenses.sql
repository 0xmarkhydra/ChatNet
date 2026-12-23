CREATE TABLE IF NOT EXISTS travel_expenses (
 user_id BIGINT NOT NULL,
 trip_id UUID NOT NULL,
 id UUID NOT NULL,
 creator_id BIGINT NOT NULL,
 paid_by BIGINT NOT NULL,
 name TEXT NOT NULL CHECK(char_length(name) BETWEEN 1 AND 120),
 amount_minor BIGINT NOT NULL CHECK(amount_minor>0 AND amount_minor<=9007199254740991),
 currency TEXT NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 day DATE NOT NULL,
 split_method TEXT NOT NULL CHECK(split_method IN ('equal','amount','parts')),
 version BIGINT NOT NULL DEFAULT 1 CHECK(version>0),
 create_hash CHAR(64) NOT NULL,
 deleted_at TIMESTAMPTZ,
 PRIMARY KEY(user_id,trip_id,id),
 FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_travel_expenses_day ON travel_expenses(user_id,trip_id,day DESC,id DESC) WHERE deleted_at IS NULL;
CREATE TABLE IF NOT EXISTS travel_expense_shares (
 user_id BIGINT NOT NULL,
 trip_id UUID NOT NULL,
 expense_id UUID NOT NULL,
 participant_id BIGINT NOT NULL CHECK(participant_id>0),
 amount_minor BIGINT NOT NULL CHECK(amount_minor>=0 AND amount_minor<=9007199254740991),
 parts BIGINT CHECK(parts>0),
 PRIMARY KEY(user_id,trip_id,expense_id,participant_id),
 FOREIGN KEY(user_id,trip_id,expense_id) REFERENCES travel_expenses(user_id,trip_id,id) ON DELETE CASCADE
);
CREATE TABLE IF NOT EXISTS travel_trip_budgets (
 user_id BIGINT NOT NULL,
 trip_id UUID NOT NULL,
 currency TEXT NOT NULL CHECK(currency ~ '^[A-Z]{3}$'),
 amount_minor BIGINT NOT NULL CHECK(amount_minor>=0 AND amount_minor<=9007199254740991),
 version BIGINT NOT NULL DEFAULT 1 CHECK(version>0),
 PRIMARY KEY(user_id,trip_id,currency),
 FOREIGN KEY(user_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE
);
