CREATE TABLE IF NOT EXISTS trusted_live_locations (
 owner_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
 session_id UUID NOT NULL,
 recipient_ids BIGINT[] NOT NULL CHECK(cardinality(recipient_ids) BETWEEN 1 AND 3 AND NOT owner_id=ANY(recipient_ids)),
 latitude DOUBLE PRECISION NOT NULL CHECK(latitude BETWEEN -90 AND 90),
 longitude DOUBLE PRECISION NOT NULL CHECK(longitude BETWEEN -180 AND 180),
 expires_at TIMESTAMPTZ NOT NULL,
 updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_trusted_live_location_expiry ON trusted_live_locations(expires_at);
CREATE INDEX IF NOT EXISTS idx_trusted_live_location_session ON trusted_live_locations(session_id);
CREATE OR REPLACE FUNCTION stop_trusted_location_on_session_delete() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 DELETE FROM trusted_live_locations WHERE owner_id=OLD.user_id AND session_id=OLD.session_id;
 RETURN OLD;
END $$;
CREATE OR REPLACE FUNCTION stop_trusted_location_on_contact_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF TG_OP='DELETE' THEN
  DELETE FROM trusted_live_locations WHERE owner_id=OLD.owner_id AND OLD.contact_id=ANY(recipient_ids);
  RETURN OLD;
 END IF;
 IF NEW.status<>'accepted' OR NOT NEW.receive_location OR NEW.version<>OLD.version THEN
  DELETE FROM trusted_live_locations WHERE owner_id=OLD.owner_id AND OLD.contact_id=ANY(recipient_ids);
 END IF;
 RETURN NEW;
END $$;
CREATE OR REPLACE FUNCTION stop_trusted_location_on_friend_change() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF OLD.status='accepted' AND NEW.status<>'accepted' THEN
  DELETE FROM trusted_live_locations WHERE (owner_id=OLD.user_low AND OLD.user_high=ANY(recipient_ids))
    OR (owner_id=OLD.user_high AND OLD.user_low=ANY(recipient_ids));
 END IF;
 RETURN NEW;
END $$;
DO $triggers$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_trusted_location_on_session_delete' AND tgrelid='auth_sessions'::regclass) THEN
  CREATE TRIGGER stop_trusted_location_on_session_delete AFTER DELETE ON auth_sessions FOR EACH ROW EXECUTE FUNCTION stop_trusted_location_on_session_delete();
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_trusted_location_on_contact_change' AND tgrelid='trusted_contacts'::regclass) THEN
  CREATE TRIGGER stop_trusted_location_on_contact_change AFTER DELETE OR UPDATE OF status,receive_location,version ON trusted_contacts FOR EACH ROW EXECUTE FUNCTION stop_trusted_location_on_contact_change();
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='stop_trusted_location_on_friend_change' AND tgrelid='friend_connections'::regclass) THEN
  CREATE TRIGGER stop_trusted_location_on_friend_change AFTER UPDATE OF status ON friend_connections FOR EACH ROW EXECUTE FUNCTION stop_trusted_location_on_friend_change();
 END IF;
END $triggers$;
