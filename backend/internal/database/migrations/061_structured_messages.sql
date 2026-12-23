ALTER TABLE messages ADD COLUMN IF NOT EXISTS kind TEXT NOT NULL DEFAULT 'text';
CREATE TABLE IF NOT EXISTS message_structured_data (
 message_id BIGINT PRIMARY KEY REFERENCES messages(id) ON DELETE CASCADE,
 payload JSONB CHECK(payload IS NULL OR jsonb_typeof(payload)='object'),
 session_id UUID,
 expires_at TIMESTAMPTZ,
 stopped_at TIMESTAMPTZ,
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_structured_live_expiry ON message_structured_data(expires_at) WHERE expires_at IS NOT NULL AND payload IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_structured_live_session ON message_structured_data(session_id) WHERE session_id IS NOT NULL AND payload IS NOT NULL;
CREATE OR REPLACE FUNCTION stop_live_location_on_session_delete() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 UPDATE message_structured_data SET payload=NULL,stopped_at=COALESCE(stopped_at,NOW())
 WHERE session_id=OLD.session_id AND expires_at IS NOT NULL AND payload IS NOT NULL;
 RETURN OLD;
END $$;
CREATE OR REPLACE FUNCTION stop_live_location_on_member_delete() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 UPDATE message_structured_data d SET payload=NULL,stopped_at=COALESCE(d.stopped_at,NOW())
 FROM messages m WHERE d.message_id=m.id AND m.user_id=OLD.user_id AND m.conversation_id=OLD.conversation_id
 AND m.kind='live_location' AND d.payload IS NOT NULL;
 RETURN OLD;
END $$;
CREATE OR REPLACE FUNCTION stop_live_location_on_block() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('chatnet:live-location-owner:' || LEAST(NEW.blocker_id,NEW.blocked_id)::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('chatnet:live-location-owner:' || GREATEST(NEW.blocker_id,NEW.blocked_id)::text,0));
 UPDATE message_structured_data d SET payload=NULL,stopped_at=COALESCE(d.stopped_at,NOW())
 FROM messages m WHERE d.message_id=m.id AND m.kind='live_location' AND d.payload IS NOT NULL
 AND EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=m.conversation_id
 AND ((m.user_id=NEW.blocker_id AND cm.user_id=NEW.blocked_id) OR (m.user_id=NEW.blocked_id AND cm.user_id=NEW.blocker_id)));
 RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION stop_location_on_message_recall() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NEW.deleted_at IS NOT NULL AND OLD.deleted_at IS NULL THEN
 UPDATE message_structured_data SET payload=NULL,stopped_at=COALESCE(stopped_at,NOW()) WHERE message_id=NEW.id;
 END IF;
 RETURN NEW;
END $$;
DO $triggers$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_live_location_on_session_delete' AND tgrelid='auth_sessions'::regclass) THEN
 CREATE TRIGGER stop_live_location_on_session_delete AFTER DELETE ON auth_sessions FOR EACH ROW EXECUTE FUNCTION stop_live_location_on_session_delete();
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_live_location_on_member_delete' AND tgrelid='conversation_members'::regclass) THEN
 CREATE TRIGGER stop_live_location_on_member_delete AFTER DELETE ON conversation_members FOR EACH ROW EXECUTE FUNCTION stop_live_location_on_member_delete();
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_live_location_on_block' AND tgrelid='user_blocks'::regclass) THEN
 CREATE TRIGGER stop_live_location_on_block AFTER INSERT ON user_blocks FOR EACH ROW EXECUTE FUNCTION stop_live_location_on_block();
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_location_on_message_recall' AND tgrelid='messages'::regclass) THEN
 CREATE TRIGGER stop_location_on_message_recall AFTER UPDATE OF deleted_at ON messages FOR EACH ROW EXECUTE FUNCTION stop_location_on_message_recall();
 END IF;
END $triggers$;
