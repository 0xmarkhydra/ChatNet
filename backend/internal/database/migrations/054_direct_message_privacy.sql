ALTER TABLE users ADD COLUMN IF NOT EXISTS who_can_message TEXT NOT NULL DEFAULT 'everyone'
 CHECK(who_can_message IN ('everyone','friends'));
CREATE INDEX IF NOT EXISTS idx_messages_conversation_sender ON messages(conversation_id,user_id);
CREATE INDEX IF NOT EXISTS idx_mls_application_sender ON e2ee_mls_events(conversation_id,sender_user_id)
 WHERE event_type='application';
