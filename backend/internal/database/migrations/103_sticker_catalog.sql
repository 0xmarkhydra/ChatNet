CREATE TABLE IF NOT EXISTS sticker_packs (
    id BIGSERIAL PRIMARY KEY,
    slug VARCHAR(64) UNIQUE NOT NULL,
    name_json JSONB NOT NULL,
    cover_url TEXT NOT NULL,
    is_official BOOLEAN NOT NULL DEFAULT TRUE,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS stickers (
    id BIGSERIAL PRIMARY KEY,
    pack_id BIGINT NOT NULL REFERENCES sticker_packs(id) ON DELETE CASCADE,
    slug VARCHAR(64) UNIQUE NOT NULL,
    kind VARCHAR(16) NOT NULL CHECK (kind IN ('sticker', 'meme')),
    group_key VARCHAR(32) NOT NULL DEFAULT 'general',
    image_url TEXT NOT NULL,
    meme_vi_url TEXT,
    labels_json JSONB NOT NULL,
    keywords TEXT NOT NULL DEFAULT '',
    width INT NOT NULL DEFAULT 384 CHECK (width > 0 AND width <= 2048),
    height INT NOT NULL DEFAULT 384 CHECK (height > 0 AND height <= 2048),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    sort_order INT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS user_sticker_favorites (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    sticker_id BIGINT NOT NULL REFERENCES stickers(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, sticker_id)
);

CREATE INDEX IF NOT EXISTS idx_stickers_pack_sort ON stickers(pack_id, sort_order) WHERE is_active;
CREATE INDEX IF NOT EXISTS idx_user_sticker_favorites_user ON user_sticker_favorites(user_id, created_at DESC);

INSERT INTO sticker_packs (slug, name_json, cover_url, is_official, is_active, sort_order)
VALUES (
    'sovi',
    '{"vi":"Sovi — Sovo gốc","en":"Sovi — Sovo Originals","zh":"Sovi — Sovo 原创","ja":"Sovi — Sovo オリジナル","ko":"Sovi — Sovo 오리지널"}'::jsonb,
    '/stickers/sovi/clean/sovi-hi.webp',
    TRUE,
    TRUE,
    10
)
ON CONFLICT (slug) DO UPDATE SET
    name_json = EXCLUDED.name_json,
    cover_url = EXCLUDED.cover_url,
    is_official = EXCLUDED.is_official,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order,
    updated_at = NOW();

WITH pack AS (SELECT id FROM sticker_packs WHERE slug = 'sovi')
INSERT INTO stickers (pack_id, slug, kind, group_key, image_url, meme_vi_url, labels_json, keywords, width, height, is_active, sort_order)
SELECT
    pack.id,
    v.slug,
    v.kind,
    v.group_key,
    v.image_url,
    v.meme_vi_url,
    v.labels_json::jsonb,
    v.keywords,
    384,
    384,
    TRUE,
    v.sort_order
FROM pack,
(VALUES
    ('sovi-hi', 'sticker', 'core', '/stickers/sovi/clean/sovi-hi.webp', NULL, '{"vi":"Chào nhé","en":"Wave hello","zh":"你好","ja":"やあ","ko":"안녕"}', 'chao hi hello wave xin chao', 1),
    ('sovi-love', 'sticker', 'core', '/stickers/sovi/clean/sovi-love.webp', NULL, '{"vi":"Thương quá","en":"Heart hug","zh":"比心","ja":"だいすき","ko":"사랑해"}', 'thuong yeu love heart tim hug', 2),
    ('sovi-laugh', 'sticker', 'core', '/stickers/sovi/clean/sovi-laugh.webp', NULL, '{"vi":"Cười xỉu","en":"Laughing hard","zh":"笑哭","ja":"大爆笑","ko":"빵터짐"}', 'cuoi xiu haha laugh lol', 3),
    ('sovi-ok', 'sticker', 'core', '/stickers/sovi/clean/sovi-ok.webp', NULL, '{"vi":"Ổn áp","en":"Cool OK","zh":"没问题","ja":"オッケー","ko":"오케이"}', 'ok on ap cool thumbs up duoc', 4),
    ('sovi-shock', 'sticker', 'moods', '/stickers/sovi/clean/sovi-shock.webp', NULL, '{"vi":"Hả? Sốc!","en":"Shocked","zh":"震惊","ja":"えっ！","ko":"헉!"}', 'ha soc shock wow omg bat ngo', 5),
    ('sovi-cry', 'sticker', 'moods', '/stickers/sovi/clean/sovi-cry.webp', NULL, '{"vi":"Buồn khóc","en":"Waterfall cry","zh":"大哭","ja":"号泣","ko":"엉엉"}', 'buon khoc cry sad tear', 6),
    ('sovi-sleepy', 'sticker', 'moods', '/stickers/sovi/clean/sovi-sleepy.webp', NULL, '{"vi":"Buồn ngủ","en":"Sleepy","zh":"困了","ja":"おやすみ","ko":"졸려"}', 'buon ngu sleep zzz met', 7),
    ('sovi-angry', 'sticker', 'moods', '/stickers/sovi/clean/sovi-angry.webp', NULL, '{"vi":"Dỗi rồi","en":"Grumpy puff","zh":"生气了","ja":"プンプン","ko":"삐짐"}', 'doi gian angry grumpy mad', 8),
    ('sovi-coffee', 'sticker', 'lifestyle', '/stickers/sovi/clean/sovi-coffee.webp', NULL, '{"vi":"Cà phê tỉnh ngủ","en":"Iced phin coffee","zh":"越南冰咖啡","ja":"ベトナムコーヒー","ko":"아이스커피"}', 'ca phe phin coffee sua da tinh ngu', 9),
    ('sovi-translate', 'sticker', 'lifestyle', '/stickers/sovi/clean/sovi-translate.webp', NULL, '{"vi":"Đang dịch AI","en":"AI translating","zh":"AI翻译中","ja":"AI翻訳中","ko":"AI 번역 중"}', 'dich ai translate headphone sovo', 10),
    ('sovi-travel', 'sticker', 'lifestyle', '/stickers/sovi/clean/sovi-travel.webp', NULL, '{"vi":"Đi du lịch thôi","en":"Let us travel","zh":"去旅行吧","ja":"旅に出よう","ko":"여행 가자"}', 'du lich travel passport non la di choi', 11),
    ('sovi-party', 'sticker', 'lifestyle', '/stickers/sovi/clean/sovi-party.webp', NULL, '{"vi":"Chúc mừng","en":"Celebrate","zh":"庆祝","ja":"おめでとう","ko":"축하해"}', 'chuc mung party confetti celebrate', 12),
    ('sovi-typing', 'sticker', 'social', '/stickers/sovi/clean/sovi-typing.webp', NULL, '{"vi":"Đang gõ...","en":"Typing fast","zh":"正在输入","ja":"入力中…","ko":"입력 중…"}', 'dang go typing phone rep nhan tin', 13),
    ('sovi-clap', 'sticker', 'social', '/stickers/sovi/clean/sovi-clap.webp', NULL, '{"vi":"Quá đỉnh","en":"Applause","zh":"太棒了","ja":"拍手","ko":"박수"}', 'qua dinh vo tay clap applause', 14),
    ('sovi-shy', 'sticker', 'social', '/stickers/sovi/clean/sovi-shy.webp', NULL, '{"vi":"Ngại quá","en":"Blushing shy","zh":"害羞","ja":"照れる","ko":"부끄러워"}', 'ngai qua shy blush xau ho', 15),
    ('sovi-cheers', 'sticker', 'social', '/stickers/sovi/clean/sovi-cheers.webp', NULL, '{"vi":"Cạn ly","en":"Boba cheers","zh":"干杯","ja":"乾杯","ko":"짠!"}', 'can ly tra sua boba cheers', 16),
    ('meme-this-is-fine', 'meme', 'meme-classic', '/stickers/sovi/clean/meme-this-is-fine.webp', '/stickers/sovi/meme-vi/meme-this-is-fine.webp', '{"vi":"Mọi chuyện vẫn ổn","en":"This is fine","zh":"一切都还好","ja":"大丈夫だよ","ko":"괜찮아"}', 'moi chuyen van on fine fire coffee meme', 17),
    ('meme-brain-lag', 'meme', 'meme-classic', '/stickers/sovi/clean/meme-brain-lag.webp', '/stickers/sovi/meme-vi/meme-brain-lag.webp', '{"vi":"Não lag","en":"Brain loading","zh":"大脑卡住了","ja":"脳がフリーズ","ko":"뇌 정지"}', 'nao lag loading lag brain dizzy meme', 18),
    ('meme-dramatic-zoom', 'meme', 'meme-classic', '/stickers/sovi/clean/meme-dramatic-zoom.webp', '/stickers/sovi/meme-vi/meme-dramatic-zoom.webp', '{"vi":"Nghi ngờ","en":"Suspicious","zh":"有点可疑","ja":"怪しいぞ","ko":"수상한데"}', 'nghi ngo ua sus detective kinh lup meme', 19),
    ('meme-mind-blown', 'meme', 'meme-classic', '/stickers/sovi/clean/meme-mind-blown.webp', '/stickers/sovi/meme-vi/meme-mind-blown.webp', '{"vi":"Giác ngộ","en":"Enlightened","zh":"悟了","ja":"悟りを開いた","ko":"깨달음"}', 'giac ngo galaxy brain cosmic mind blown meme', 20),
    ('meme-waiting-forever', 'meme', 'meme-viet', '/stickers/sovi/clean/meme-waiting-forever.webp', '/stickers/sovi/meme-vi/meme-waiting-forever.webp', '{"vi":"Đợi mòn mỏi","en":"Waiting forever","zh":"等得好苦","ja":"待ちくたびれた","ko":"하염없이 대기"}', 'doi mon moi chua thay rep waiting seen meme', 21),
    ('meme-take-my-money', 'meme', 'meme-viet', '/stickers/sovi/clean/meme-take-my-money.webp', '/stickers/sovi/meme-vi/meme-take-my-money.webp', '{"vi":"Chốt đơn!","en":"Take my coins","zh":"买它！","ja":"即買い！","ko":"당장 사!"}', 'chot don mua tien coins shopping money meme', 22),
    ('meme-no-more-work', 'meme', 'meme-viet', '/stickers/sovi/clean/meme-no-more-work.webp', '/stickers/sovi/meme-vi/meme-no-more-work.webp', '{"vi":"Hết cứu","en":"Melted done","zh":"没救了","ja":"もう無理…","ko":"녹아내림"}', 'het cuu tan chay mochi tired surrender meme', 23),
    ('meme-flex-rich', 'meme', 'meme-viet', '/stickers/sovi/clean/meme-flex-rich.webp', '/stickers/sovi/meme-vi/meme-flex-rich.webp', '{"vi":"Kính ngầu / Flex","en":"Deal with it","zh":"稳得很","ja":"余裕だね","ko":"여유만만"}', 'kinh ngau flex cool sunglasses deal meme', 24)
) AS v(slug, kind, group_key, image_url, meme_vi_url, labels_json, keywords, sort_order)
ON CONFLICT (slug) DO UPDATE SET
    pack_id = EXCLUDED.pack_id,
    kind = EXCLUDED.kind,
    group_key = EXCLUDED.group_key,
    image_url = EXCLUDED.image_url,
    meme_vi_url = EXCLUDED.meme_vi_url,
    labels_json = EXCLUDED.labels_json,
    keywords = EXCLUDED.keywords,
    width = EXCLUDED.width,
    height = EXCLUDED.height,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order;
