-- One row per business change. Recipients are captured in the same transaction.
CREATE TABLE IF NOT EXISTS realtime_outbox (
    id BIGSERIAL PRIMARY KEY,
    event_key UUID NOT NULL DEFAULT gen_random_uuid(),
    event_type TEXT NOT NULL,
    conversation_id BIGINT NOT NULL DEFAULT 0,
    message_id BIGINT NOT NULL DEFAULT 0,
    removed_user_id BIGINT NOT NULL DEFAULT 0,
    recipients BIGINT[] NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE OR REPLACE FUNCTION enqueue_realtime_change() RETURNS trigger AS $outbox$
DECLARE
    room BIGINT := 0;
    message BIGINT := 0;
    removed BIGINT := 0;
    audience BIGINT[];
    kind TEXT;
BEGIN
    IF TG_TABLE_NAME = 'messages' THEN
        IF TG_OP = 'DELETE' THEN RETURN OLD; END IF;
        IF TG_OP = 'UPDATE' AND NEW.text IS NOT DISTINCT FROM OLD.text
           AND NEW.edited_at IS NOT DISTINCT FROM OLD.edited_at
           AND NEW.deleted_at IS NOT DISTINCT FROM OLD.deleted_at THEN RETURN NEW; END IF;
        room := NEW.conversation_id;
        message := NEW.id;
        kind := CASE WHEN TG_OP = 'INSERT' THEN 'message' ELSE 'message.updated' END;
        SELECT array_agg(user_id ORDER BY user_id) INTO audience FROM conversation_members WHERE conversation_id=room;
    ELSIF TG_TABLE_NAME = 'friend_connections' THEN
        IF TG_OP = 'UPDATE' AND NEW.status IS NOT DISTINCT FROM OLD.status THEN RETURN NEW; END IF;
        kind := 'friend.updated';
        IF TG_OP = 'DELETE' THEN audience := ARRAY[OLD.user_low, OLD.user_high];
        ELSE audience := ARRAY[NEW.user_low, NEW.user_high]; END IF;
    ELSIF TG_TABLE_NAME = 'user_blocks' THEN
        IF TG_OP = 'UPDATE' THEN RETURN NEW; END IF;
        kind := 'privacy.updated';
        IF TG_OP = 'DELETE' THEN audience := ARRAY[OLD.blocker_id, OLD.blocked_id];
        ELSE audience := ARRAY[NEW.blocker_id, NEW.blocked_id]; END IF;
    ELSIF TG_TABLE_NAME = 'conversation_members' THEN
        IF TG_OP = 'UPDATE' AND NEW.role IS NOT DISTINCT FROM OLD.role THEN RETURN NEW; END IF;
        IF TG_OP = 'DELETE' THEN room := OLD.conversation_id; removed := OLD.user_id;
        ELSE room := NEW.conversation_id; END IF;
        IF NOT EXISTS (SELECT 1 FROM conversations WHERE id=room AND type='group') THEN
            IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
        END IF;
        kind := 'conversation.updated';
        SELECT array_agg(user_id ORDER BY user_id) INTO audience FROM conversation_members WHERE conversation_id=room;
        IF removed > 0 THEN audience := array_append(COALESCE(audience, ARRAY[]::bigint[]), removed); END IF;
    END IF;
    IF cardinality(audience) > 0 THEN
        INSERT INTO realtime_outbox(event_type,conversation_id,message_id,removed_user_id,recipients)
        VALUES(kind,room,message,removed,audience);
    END IF;
    IF TG_OP = 'DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END;
$outbox$ LANGUAGE plpgsql;

DO $triggers$
DECLARE table_name TEXT;
BEGIN
    FOREACH table_name IN ARRAY ARRAY['messages','friend_connections','user_blocks','conversation_members'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_trigger WHERE tgrelid=table_name::regclass AND tgname='realtime_outbox_change') THEN
            EXECUTE format('CREATE TRIGGER realtime_outbox_change AFTER INSERT OR UPDATE OR DELETE ON %I FOR EACH ROW EXECUTE FUNCTION enqueue_realtime_change()', table_name);
        END IF;
    END LOOP;
END;
$triggers$;
