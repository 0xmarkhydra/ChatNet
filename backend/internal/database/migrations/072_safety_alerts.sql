CREATE TABLE IF NOT EXISTS safety_alerts (
 id BIGSERIAL PRIMARY KEY,
 sender_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 client_id TEXT NOT NULL,
 fingerprint CHAR(64) NOT NULL,
 kind TEXT NOT NULL CHECK(kind IN ('safe','help')),
 latitude DOUBLE PRECISION,
 longitude DOUBLE PRECISION,
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 UNIQUE(sender_id,client_id),
 CHECK((latitude IS NULL AND longitude IS NULL) OR
 (latitude IS NOT NULL AND longitude IS NOT NULL AND latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180))
);
CREATE TABLE IF NOT EXISTS safety_alert_recipients (
 id BIGINT PRIMARY KEY DEFAULT nextval('post_mentions_id_seq'),
 alert_id BIGINT NOT NULL REFERENCES safety_alerts(id) ON DELETE CASCADE,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 trusted_version BIGINT NOT NULL,
 location_granted BOOLEAN NOT NULL,
 push_key UUID NOT NULL DEFAULT gen_random_uuid() UNIQUE,
 push_status TEXT NOT NULL DEFAULT 'pending' CHECK(push_status IN ('pending','sending','accepted','partial','failed','unknown','unavailable','no_subscription','skipped','revoked','expired')),
 attempted_at TIMESTAMPTZ,
 read_at TIMESTAMPTZ,
 dismissed_at TIMESTAMPTZ,
 UNIQUE(alert_id,user_id)
);
CREATE INDEX IF NOT EXISTS idx_safety_alert_recipient_user ON safety_alert_recipients(user_id,id);
CREATE OR REPLACE VIEW visible_safety_alert_recipients AS
 SELECT r.id,r.alert_id,r.user_id,(r.location_granted AND t.receive_location) AS location_granted
 FROM safety_alert_recipients r JOIN safety_alerts a ON a.id=r.alert_id
 JOIN trusted_contacts t ON t.owner_id=a.sender_id AND t.contact_id=r.user_id AND t.version=r.trusted_version AND t.status='accepted'
 JOIN friend_connections f ON f.user_low=t.friend_low AND f.user_high=t.friend_high AND f.status='accepted'
 WHERE (t.receive_safety OR (a.kind='help' AND r.location_granted AND t.receive_location))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=a.sender_id AND b.blocked_id=r.user_id) OR (b.blocked_id=a.sender_id AND b.blocker_id=r.user_id));
