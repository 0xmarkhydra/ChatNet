CREATE INDEX IF NOT EXISTS idx_friend_request_events_recipient_time ON friend_request_events(recipient_id, created_at DESC, id DESC);
