-- Travel discovery is opt-in; no location coordinates or private itinerary are copied.
CREATE TABLE IF NOT EXISTS travel_hub_entries (
 id BIGSERIAL PRIMARY KEY,
 owner_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 client_id UUID NOT NULL,
 kind TEXT NOT NULL CHECK(kind IN ('question','event','companion')),
 title TEXT NOT NULL CHECK(char_length(title) BETWEEN 1 AND 120),
 body TEXT NOT NULL CHECK(char_length(body) BETWEEN 1 AND 2000),
 place_id TEXT NOT NULL REFERENCES places(id),
 topic_key TEXT NOT NULL REFERENCES topics(key) ON UPDATE CASCADE,
 start_date DATE,
 end_date DATE,
 capacity INT NOT NULL DEFAULT 0,
 published BOOLEAN NOT NULL DEFAULT FALSE,
 cancelled BOOLEAN NOT NULL DEFAULT FALSE,
 trip_id UUID,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
 UNIQUE(owner_id,client_id),
 FOREIGN KEY(owner_id,trip_id) REFERENCES travel_trips(user_id,id) ON DELETE CASCADE,
 CHECK((kind='question' AND start_date IS NULL AND end_date IS NULL AND capacity=0 AND trip_id IS NULL)
 OR (kind IN ('event','companion') AND start_date IS NOT NULL AND end_date IS NOT NULL AND end_date>=start_date AND capacity BETWEEN 1 AND 30)),
 CHECK(trip_id IS NULL OR kind='companion')
);
CREATE INDEX IF NOT EXISTS travel_hub_public ON travel_hub_entries(kind,place_id,id DESC) WHERE published AND NOT cancelled;
CREATE INDEX IF NOT EXISTS travel_hub_owner ON travel_hub_entries(owner_id,id DESC);
CREATE TABLE IF NOT EXISTS travel_hub_answers (
 id BIGSERIAL PRIMARY KEY, entry_id BIGINT NOT NULL REFERENCES travel_hub_entries(id) ON DELETE CASCADE,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE, client_id UUID NOT NULL,
 body TEXT NOT NULL CHECK(char_length(body) BETWEEN 1 AND 2000),
 helpful BOOLEAN NOT NULL DEFAULT FALSE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(), UNIQUE(entry_id,user_id,client_id)
);
CREATE INDEX IF NOT EXISTS travel_hub_answer_entry ON travel_hub_answers(entry_id,id DESC);
CREATE UNIQUE INDEX IF NOT EXISTS travel_hub_one_helpful ON travel_hub_answers(entry_id) WHERE helpful;
CREATE TABLE IF NOT EXISTS travel_hub_members (
 entry_id BIGINT NOT NULL REFERENCES travel_hub_entries(id) ON DELETE CASCADE,
 user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
 accepted BOOLEAN NOT NULL DEFAULT FALSE,
 created_at TIMESTAMPTZ NOT NULL DEFAULT now(), PRIMARY KEY(entry_id,user_id)
);
CREATE INDEX IF NOT EXISTS travel_hub_member_user ON travel_hub_members(user_id,entry_id);
CREATE TABLE IF NOT EXISTS travel_local_preferences (
 user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
 enabled BOOLEAN NOT NULL DEFAULT FALSE
);
-- Reuse the existing reviewed report queue.
-- Keep the constraint name expected by 035 on subsequent migration runs.
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conrelid='feed_reports'::regclass
   AND conname='feed_reports_target_kind_check' AND strpos(pg_get_constraintdef(oid),'travel_reply')>0 AND strpos(pg_get_constraintdef(oid),'place_review')>0) THEN
  ALTER TABLE feed_reports DROP CONSTRAINT IF EXISTS feed_reports_target_kind_check,
   DROP CONSTRAINT IF EXISTS feed_reports_target_type_check,
   ADD CONSTRAINT feed_reports_target_kind_check
   CHECK(target_type IN ('post','comment','story','community','place_review','travel_entry','travel_reply'));
 END IF;
END $$;

-- Revoking a trip's opt-in or changing its dates also revokes its companion listing.
CREATE OR REPLACE FUNCTION sovo_revoke_trip_companions() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF NOT NEW.current_trip OR NOT NEW.shared OR NOT NEW.looking_for_companion OR NEW.start_date<>OLD.start_date OR NEW.end_date<>OLD.end_date THEN
  WITH revoked AS (UPDATE travel_hub_entries SET published=false WHERE owner_id=NEW.user_id AND trip_id=NEW.id AND published RETURNING id)
   DELETE FROM travel_hub_members WHERE entry_id IN (SELECT id FROM revoked);
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS sovo_revoke_trip_companions_trigger ON travel_trips;
CREATE TRIGGER sovo_revoke_trip_companions_trigger AFTER UPDATE OF current_trip,shared,looking_for_companion,start_date,end_date ON travel_trips
 FOR EACH ROW EXECUTE FUNCTION sovo_revoke_trip_companions();
-- Chat and Feed share the same block policy. A block also withdraws registrations.
CREATE OR REPLACE FUNCTION sovo_revoke_blocked_registrations() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 DELETE FROM travel_hub_members m USING travel_hub_entries e WHERE m.entry_id=e.id AND
 ((e.owner_id=NEW.blocker_id AND m.user_id=NEW.blocked_id) OR (e.owner_id=NEW.blocked_id AND m.user_id=NEW.blocker_id));
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS sovo_revoke_blocked_registrations_trigger ON user_blocks;
CREATE TRIGGER sovo_revoke_blocked_registrations_trigger AFTER INSERT ON user_blocks
 FOR EACH ROW EXECUTE FUNCTION sovo_revoke_blocked_registrations();
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS group_place_id TEXT REFERENCES places(id);
CREATE INDEX IF NOT EXISTS travel_public_groups ON conversations(group_place_id,id DESC) WHERE type='group' AND group_visibility='public';

-- A later opt-in must not automatically restore a withdrawn listing or its roster.
CREATE OR REPLACE FUNCTION sovo_revoke_passport_companions() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
 IF OLD.visibility='details' AND (TG_OP='DELETE' OR NEW.visibility<>'details') THEN
  WITH revoked AS (
   UPDATE travel_hub_entries SET published=false
   WHERE owner_id=OLD.user_id AND trip_id IS NOT NULL AND published RETURNING id
  )
  DELETE FROM travel_hub_members WHERE entry_id IN (SELECT id FROM revoked);
 END IF;
 RETURN NULL;
END $$;
DROP TRIGGER IF EXISTS sovo_revoke_passport_companions_trigger ON travel_passport_settings;
CREATE TRIGGER sovo_revoke_passport_companions_trigger AFTER UPDATE OF visibility OR DELETE ON travel_passport_settings
 FOR EACH ROW EXECUTE FUNCTION sovo_revoke_passport_companions();
