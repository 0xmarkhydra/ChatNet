-- Private callback reminders, one per source call and recipient.
CREATE TABLE IF NOT EXISTS call_callback_reminders (
    call_id VARCHAR(40) NOT NULL,
    user_id BIGINT NOT NULL,
    due_at TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    notified_at TIMESTAMPTZ,
    cancelled_at TIMESTAMPTZ,
    PRIMARY KEY(call_id,user_id),
    FOREIGN KEY(call_id,user_id) REFERENCES call_participants(call_id,user_id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_call_callback_reminders_due
 ON call_callback_reminders(due_at,call_id,user_id)
 WHERE notified_at IS NULL AND cancelled_at IS NULL;
