-- Alias targets are curated. Custom keys remain reserved for old links.
CREATE TABLE IF NOT EXISTS topic_aliases (
    alias_key TEXT PRIMARY KEY,
    topic_key TEXT NOT NULL REFERENCES topics(key),
    CHECK (alias_key <> topic_key)
);
CREATE INDEX IF NOT EXISTS topic_alias_target ON topic_aliases(topic_key);
CREATE TABLE IF NOT EXISTS topic_merge_audit (
    id BIGSERIAL PRIMARY KEY,
    actor_id BIGINT REFERENCES users(id) ON DELETE SET NULL,
    source_key TEXT NOT NULL,
    target_key TEXT NOT NULL,
    posts_changed BIGINT NOT NULL,
    preferences_changed BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE OR REPLACE FUNCTION sovo_resolve_topic_aliases() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM topic_aliases WHERE alias_key=ANY(NEW.topic_keys)) THEN
        RETURN NEW;
    END IF;
    SELECT array_agg(k ORDER BY pos),array_agg(n ORDER BY pos)
    INTO NEW.topic_keys,NEW.topic_names
    FROM (
        SELECT DISTINCT ON (COALESCE(a.topic_key,v.key))
            COALESCE(a.topic_key,v.key) AS k,COALESCE(t.name,v.name) AS n,v.pos
        FROM unnest(NEW.topic_keys,NEW.topic_names) WITH ORDINALITY AS v(key,name,pos)
        LEFT JOIN topic_aliases a ON a.alias_key=v.key
        LEFT JOIN topics t ON t.key=a.topic_key
        ORDER BY COALESCE(a.topic_key,v.key),v.pos
    ) resolved;
    NEW.topic_key := NEW.topic_keys[1];
    NEW.topic_name := NEW.topic_names[1];
    RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS sovo_topic_alias_trigger ON posts;
CREATE TRIGGER sovo_topic_alias_trigger BEFORE INSERT OR UPDATE OF topic_keys,topic_names,visibility
ON posts FOR EACH ROW EXECUTE FUNCTION sovo_resolve_topic_aliases();
