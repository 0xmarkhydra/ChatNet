CREATE SEQUENCE IF NOT EXISTS trusted_contact_version_seq;
CREATE TABLE IF NOT EXISTS trusted_contacts (
 owner_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 contact_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 friend_low BIGINT NOT NULL,
 friend_high BIGINT NOT NULL,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','accepted')),
 requested_safety BOOLEAN NOT NULL,
 requested_location BOOLEAN NOT NULL,
 receive_safety BOOLEAN NOT NULL DEFAULT FALSE,
 receive_location BOOLEAN NOT NULL DEFAULT FALSE,
 version BIGINT NOT NULL DEFAULT nextval('trusted_contact_version_seq') CHECK(version>0),
 created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
 accepted_at TIMESTAMPTZ,
 PRIMARY KEY(owner_id,contact_id),
 FOREIGN KEY(friend_low,friend_high) REFERENCES friend_connections(user_low,user_high) ON DELETE CASCADE,
 CHECK(owner_id<>contact_id AND friend_low=LEAST(owner_id,contact_id) AND friend_high=GREATEST(owner_id,contact_id)),
 CHECK(requested_safety OR requested_location),
 CHECK((NOT receive_safety OR requested_safety) AND (NOT receive_location OR requested_location)),
 CHECK((status='pending' AND NOT receive_safety AND NOT receive_location AND accepted_at IS NULL)
 OR (status='accepted' AND (receive_safety OR receive_location) AND accepted_at IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_trusted_contacts_incoming ON trusted_contacts(contact_id,owner_id);
CREATE INDEX IF NOT EXISTS idx_trusted_contacts_friend ON trusted_contacts(friend_low,friend_high);
CREATE OR REPLACE FUNCTION remove_trusted_contacts_on_block() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('chatnet:follow:' || LEAST(NEW.blocker_id,NEW.blocked_id)::text || ':' || GREATEST(NEW.blocker_id,NEW.blocked_id)::text,0));
 DELETE FROM trusted_contacts WHERE friend_low=LEAST(NEW.blocker_id,NEW.blocked_id) AND friend_high=GREATEST(NEW.blocker_id,NEW.blocked_id);
 RETURN NEW;
END $$;
DO $trusted_triggers$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname='remove_trusted_contacts_on_block' AND tgrelid='user_blocks'::regclass) THEN
 CREATE TRIGGER remove_trusted_contacts_on_block AFTER INSERT ON user_blocks FOR EACH ROW EXECUTE FUNCTION remove_trusted_contacts_on_block();
 END IF;
END $trusted_triggers$;
