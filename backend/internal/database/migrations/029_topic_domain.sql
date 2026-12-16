-- Additive topic domain; legacy post arrays remain the write contract for older clients.
CREATE TABLE IF NOT EXISTS topic_categories (
    key TEXT PRIMARY KEY,
    name TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS topics (
    key TEXT PRIMARY KEY,
    name TEXT NOT NULL,
    category_key TEXT REFERENCES topic_categories(key),
    description TEXT NOT NULL DEFAULT '',
    curated BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS post_topics (
    post_id BIGINT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    topic_key TEXT NOT NULL REFERENCES topics(key),
    PRIMARY KEY(post_id, topic_key)
);
CREATE INDEX IF NOT EXISTS idx_post_topics_key ON post_topics(topic_key, post_id);
CREATE TABLE IF NOT EXISTS topic_preferences (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    topic_key TEXT NOT NULL REFERENCES topics(key),
    preference TEXT NOT NULL CHECK(preference IN ('follow','mute')),
    PRIMARY KEY(user_id, topic_key)
);
INSERT INTO topic_categories(key,name) VALUES
 ('travel','Du lịch & Khám phá'),('food','Ẩm thực'),('life','Cuộc sống'),
 ('nature','Thiên nhiên'),('culture','Văn hóa'),('creative','Nhiếp ảnh'),
 ('stay','Lưu trú'),('transport','Giao thông'),('guides','Kinh nghiệm'),
 ('social','Kết nối'),('events','Sự kiện'),('qa','Hỏi đáp')
ON CONFLICT (key) DO NOTHING;
INSERT INTO topics(key,name,category_key,curated) VALUES
 ('du lịch','Du lịch','travel',true),('du lịch tự túc','Du lịch tự túc','travel',true),
 ('phượt','Phượt','travel',true),('trekking','Trekking','travel',true),
 ('ẩm thực','Ẩm thực','food',true),('cà phê','Cà phê','food',true),
 ('đặc sản','Đặc sản','food',true),('đời thường','Đời thường','life',true),
 ('cuộc sống','Cuộc sống','life',true),('thiên nhiên','Thiên nhiên','nature',true),
 ('săn mây','Săn mây','nature',true),('biển đảo','Biển đảo','nature',true),
 ('văn hóa','Văn hóa','culture',true),('lễ hội','Lễ hội','culture',true),
 ('nhiếp ảnh','Nhiếp ảnh','creative',true),('vlog','Vlog','creative',true),
 ('homestay','Homestay','stay',true),('nghỉ dưỡng','Nghỉ dưỡng','stay',true),
 ('xe máy','Xe máy','transport',true),('tàu hỏa','Tàu hỏa','transport',true),
 ('kinh nghiệm du lịch','Kinh nghiệm du lịch','guides',true),('lịch trình','Lịch trình','guides',true),
 ('bạn đồng hành','Bạn đồng hành','social',true),('giao lưu','Giao lưu','social',true),
 ('sự kiện','Sự kiện','events',true),('hỏi đáp','Hỏi đáp','qa',true)
ON CONFLICT(key) DO UPDATE SET curated=true, category_key=EXCLUDED.category_key, name=EXCLUDED.name;
INSERT INTO topics(key,name)
 SELECT DISTINCT ON (t.key) t.key,t.name
 FROM posts p CROSS JOIN LATERAL unnest(p.topic_keys,p.topic_names) t(key,name)
 WHERE p.visibility='public' AND p.community_id IS NULL AND t.key<>'' AND t.name<>''
 ORDER BY t.key,p.id
ON CONFLICT(key) DO NOTHING;
INSERT INTO post_topics(post_id,topic_key)
 SELECT p.id,t.key FROM posts p CROSS JOIN LATERAL unnest(p.topic_keys) t(key)
 JOIN topics c ON c.key=t.key
 WHERE p.visibility='public' AND p.community_id IS NULL
ON CONFLICT DO NOTHING;
CREATE OR REPLACE FUNCTION sovo_sync_post_topics() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM post_topics WHERE post_id=NEW.id;
    IF NEW.visibility='public' AND NEW.community_id IS NULL THEN
        INSERT INTO topics(key,name)
        SELECT DISTINCT ON (t.key) t.key,t.name FROM unnest(NEW.topic_keys,NEW.topic_names) t(key,name)
        WHERE t.key<>'' AND t.name<>'' ORDER BY t.key,t.name
        ON CONFLICT(key) DO NOTHING;
        INSERT INTO post_topics(post_id,topic_key)
        SELECT NEW.id,t.key FROM unnest(NEW.topic_keys) t(key) JOIN topics c ON c.key=t.key
        ON CONFLICT DO NOTHING;
    END IF;
    RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS sovo_sync_post_topics_trigger ON posts;
CREATE TRIGGER sovo_sync_post_topics_trigger AFTER INSERT OR UPDATE OF topic_keys,topic_names,visibility,community_id
 ON posts FOR EACH ROW EXECUTE FUNCTION sovo_sync_post_topics();
CREATE TABLE IF NOT EXISTS topic_onboarding (
 user_id BIGINT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
 completed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
