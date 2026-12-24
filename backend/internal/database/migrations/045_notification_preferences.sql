CREATE TABLE IF NOT EXISTS notification_preferences (
 user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
 direct_messages BOOLEAN NOT NULL DEFAULT TRUE,
 group_messages BOOLEAN NOT NULL DEFAULT TRUE,
 calls BOOLEAN NOT NULL DEFAULT TRUE,
 friend_requests BOOLEAN NOT NULL DEFAULT TRUE,
 post_activity BOOLEAN NOT NULL DEFAULT TRUE,
 show_preview BOOLEAN NOT NULL DEFAULT TRUE,
 quiet_enabled BOOLEAN NOT NULL DEFAULT FALSE,
 quiet_start TEXT NOT NULL DEFAULT '22:00' CHECK (quiet_start ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
 quiet_end TEXT NOT NULL DEFAULT '07:00' CHECK (quiet_end ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
 time_zone TEXT NOT NULL DEFAULT 'Asia/Ho_Chi_Minh'
);
