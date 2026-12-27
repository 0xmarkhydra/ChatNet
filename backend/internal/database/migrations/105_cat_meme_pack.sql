INSERT INTO sticker_packs (slug, name_json, cover_url, is_official, is_active, sort_order)
VALUES
    ('real-cats', '{"vi":"Meme Mèo Thực","en":"Real Cat Memes","zh":"真猫表情包","ja":"リアル猫ミーム","ko":"리얼 고양이 밈"}'::jsonb, '/stickers/cats/meme-vi/cat-01-curious.webp', TRUE, TRUE, 60)
ON CONFLICT (slug) DO UPDATE SET
    name_json = EXCLUDED.name_json,
    cover_url = EXCLUDED.cover_url,
    is_official = EXCLUDED.is_official,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order,
    updated_at = NOW();

INSERT INTO stickers (pack_id, slug, kind, group_key, image_url, meme_vi_url, labels_json, keywords, suggest_phrases, width, height, is_active, sort_order)
SELECT
    p.id, v.slug, v.kind, v.group_key, v.image_url, v.meme_vi_url,
    v.labels_json::jsonb, v.keywords, v.suggest_phrases, 384, 384, TRUE, v.sort_order
FROM (VALUES
    ('real-cats', 'cat-01-curious', 'meme', 'cats', '/stickers/cats/clean/cat-01-curious.webp', '/stickers/cats/meme-vi/cat-01-curious.webp', '{"vi":"Hả? Gì cơ?","en":"Curious tilt","zh":"嗯？什么？","ja":"ん？なあに？","ko":"응? 뭐라고?"}', 'meo hoi cham hoi ha gi co curious tilt question', 'meo hoi,ha gi co,gi co,cham hoi,meo ngac nhien', 1),
    ('real-cats', 'cat-02-shock', 'meme', 'cats', '/stickers/cats/clean/cat-02-shock.webp', '/stickers/cats/meme-vi/cat-02-shock.webp', '{"vi":"Sốc tận nóc","en":"Shocked","zh":"震惊","ja":"びっくり！","ko":"깜짝!"}', 'meo soc bang hoang shock omg surprised lightning', 'meo soc,soc tan noc,bang hoang,gi vay troi,omg', 2),
    ('real-cats', 'cat-03-side-eye', 'meme', 'cats', '/stickers/cats/clean/cat-03-side-eye.webp', '/stickers/cats/meme-vi/cat-03-side-eye.webp', '{"vi":"Liếc xéo","en":"Side-eye","zh":"斜眼看","ja":"ジト目","ko":"눈치"}', 'meo liec xeo hmm side eye nghi ngo', 'liec xeo,meo liec,hmm,de xem,nghi qua', 3),
    ('real-cats', 'cat-04-blank', 'meme', 'cats', '/stickers/cats/clean/cat-04-blank.webp', '/stickers/cats/meme-vi/cat-04-blank.webp', '{"vi":"Não trống rỗng","en":"Blank stare","zh":"放空呆滞","ja":"真顔","ko":"멍때림"}', 'meo nao trong rong blank disconnected loading ngo', 'nao trong rong,mat ket noi,disconnected,meo ngo,mat hon,trang tinh', 4),
    ('real-cats', 'cat-05-smirk', 'meme', 'cats', '/stickers/cats/clean/cat-05-smirk.webp', '/stickers/cats/meme-vi/cat-05-smirk.webp', '{"vi":"Cười nhếch mép","en":"Cheeky smirk","zh":"坏笑","ja":"ニヤリ","ko":"씨익"}', 'meo nhech mep cool kinh ram smirk sunglasses', 'meo ngau,kinh ram,nhech mep,meo cool,oach', 5),
    ('real-cats', 'cat-06-laugh', 'meme', 'cats', '/stickers/cats/clean/cat-06-laugh.webp', '/stickers/cats/meme-vi/cat-06-laugh.webp', '{"vi":"Cười tít mắt","en":"Happy laugh","zh":"眯眼笑","ja":"満面の笑み","ko":"빵긋"}', 'meo cuoi tit mat haha laugh tear vui', 'meo cuoi,cuoi ra nuoc mat,ha ha,cuoi tit mat', 6),
    ('real-cats', 'cat-07-blep', 'meme', 'cats', '/stickers/cats/clean/cat-07-blep.webp', '/stickers/cats/meme-vi/cat-07-blep.webp', '{"vi":"Lè lưỡi ngố","en":"Tiny blep","zh":"吐舌卖萌","ja":"てへぺろ","ko":"메롱"}', 'meo le luoi ngo hi hi blep cute blossom blush', 'meo le luoi,hi hi,le luoi,ngo nghech,blep', 7),
    ('real-cats', 'cat-08-judging', 'meme', 'cats', '/stickers/cats/clean/cat-08-judging.webp', '/stickers/cats/meme-vi/cat-08-judging.webp', '{"vi":"Nheo mắt phán xét","en":"Squint judge","zh":"眯眼审视","ja":"じっと見る","ko":"의심 눈초리"}', 'meo nheo mat phan xet sus mustache judge', 'phan xet,nheo mat,meo phan xet,sus,kha nghi', 8),
    ('real-cats', 'cat-09-sad-eyes', 'meme', 'cats', '/stickers/cats/clean/cat-09-sad-eyes.webp', '/stickers/cats/meme-vi/cat-09-sad-eyes.webp', '{"vi":"Mắt rưng rưng","en":"Sad pleading","zh":"委屈巴巴","ja":"うるうる","ko":"글썽글썽"}', 'meo mat rung rung buon khoc sad pleading shy', 'rung rung,meo buon,toi nghiep,tui than,pleading', 9),
    ('real-cats', 'cat-10-pout', 'meme', 'cats', '/stickers/cats/clean/cat-10-pout.webp', '/stickers/cats/meme-vi/cat-10-pout.webp', '{"vi":"Dỗi nặng","en":"Grumpy pout","zh":"不开心","ja":"むすっ","ko":"뾰루퉁"}', 'meo doi nang rain cloud pout grumpy', 'doi nang,meo doi,kho chiu,rain cloud,gian doi', 10),
    ('real-cats', 'cat-11-panic', 'meme', 'cats', '/stickers/cats/clean/cat-11-panic.webp', '/stickers/cats/meme-vi/cat-11-panic.webp', '{"vi":"Ôm đầu hoảng hốt","en":"Paws on head","zh":"抱头崩溃","ja":"頭を抱える","ko":"멘붕"}', 'meo om dau hoang hot panic stress sweat', 'hoang hot,om dau,meo hoang,toang roi,stress,vo dau', 11),
    ('real-cats', 'cat-12-tired', 'meme', 'cats', '/stickers/cats/clean/cat-12-tired.webp', '/stickers/cats/meme-vi/cat-12-tired.webp', '{"vi":"Bẹp dí hết pin","en":"Exhausted flat","zh":"累瘫了","ja":"ぐったり","ko":"지침"}', 'meo bep di het pin 0% tired flat exhausted', 'het pin,0%,bep di,can pin,kiet suc,meo met', 12),
    ('real-cats', 'cat-13-grumpy', 'meme', 'cats', '/stickers/cats/clean/cat-13-grumpy.webp', '/stickers/cats/meme-vi/cat-13-grumpy.webp', '{"vi":"Mặt quạu","en":"Grumpy ears","zh":"炸毛生气","ja":"イライラ","ko":"심기 불편"}', 'meo mat quau tuc a grumpy angry ears', 'mat quau,tuc a,meo quau,meo gian,cau co,buc minh', 13),
    ('real-cats', 'cat-14-scream', 'meme', 'cats', '/stickers/cats/clean/cat-14-scream.webp', '/stickers/cats/meme-vi/cat-14-scream.webp', '{"vi":"Gào hết cỡ","en":"Dramatic meow","zh":"大声尖叫","ja":"絶叫","ko":"절규"}', 'meo gao het co aaaaa scream dramatic meow', 'gao het co,aaaaa,la het,cuu voi,meo gao', 14),
    ('real-cats', 'cat-15-wave', 'meme', 'cats', '/stickers/cats/clean/cat-15-wave.webp', '/stickers/cats/meme-vi/cat-15-wave.webp', '{"vi":"Giơ tay xin chào","en":"Raised paw","zh":"举爪打招呼","ja":"はーい","ko":"손!"}', 'meo gio tay xin chao hi wave paw hello', 'meo chao,gio tay,hi ne,chao ca nha,xin chao', 15),
    ('real-cats', 'cat-16-glare', 'meme', 'cats', '/stickers/cats/clean/cat-16-glare.webp', '/stickers/cats/meme-vi/cat-16-glare.webp', '{"vi":"Nhìn đầy sát khí","en":"Intense glare","zh":"死亡凝视","ja":"睨み","ko":"노려보기"}', 'meo nhin day sat khi gi do glare angry stare', 'sat khi,gi do,nhin gi,cay cu,liec gian', 16),
    ('real-cats', 'cat-17-polite', 'meme', 'cats', '/stickers/cats/clean/cat-17-polite.webp', '/stickers/cats/meme-vi/cat-17-polite.webp', '{"vi":"Cười lịch sự","en":"Polite smile","zh":"礼貌微笑","ja":"おすまし笑顔","ko":"예의 바른 미소"}', 'meo cuoi lich su halo polite smile cute', 'lich su,cuoi guong,meo ngoan,hien lanh,thien than', 17),
    ('real-cats', 'cat-18-beg', 'meme', 'cats', '/stickers/cats/clean/cat-18-beg.webp', '/stickers/cats/meme-vi/cat-18-beg.webp', '{"vi":"Chắp tay năn nỉ","en":"Begging please","zh":"双手合十求求","ja":"お願い","ko":"제발"}', 'meo chap tay nan ni please beg kitten', 'nan ni,lam on,xin day,meo nan ni,please', 18),
    ('real-cats', 'cat-19-bliss', 'meme', 'cats', '/stickers/cats/clean/cat-19-bliss.webp', '/stickers/cats/meme-vi/cat-19-bliss.webp', '{"vi":"Phê pha mãn nguyện","en":"Pure bliss","zh":"一脸享受","ja":"うっとり","ko":"황홀"}', 'meo phe pha man nguyen bliss heart pray', 'phe pha,man nguyen,suong qua,da qua,bliss', 19),
    ('real-cats', 'cat-20-peek', 'meme', 'cats', '/stickers/cats/clean/cat-20-peek.webp', '/stickers/cats/meme-vi/cat-20-peek.webp', '{"vi":"Ló mặt hóng","en":"Sneaky peek","zh":"探头偷看","ja":"ちらっ","ko":"빼꼼"}', 'meo lo mat hong sneak peek black cat', 'lo mat,hong chuyen,meo hong,ngo nghieng,peek', 20),
    ('real-cats', 'cat-21-yawn', 'meme', 'cats', '/stickers/cats/clean/cat-21-yawn.webp', '/stickers/cats/meme-vi/cat-21-yawn.webp', '{"vi":"Ngáp rách miệng","en":"Huge yawn","zh":"打大哈欠","ja":"大あくび","ko":"하품"}', 'meo ngap rach mieng huge yawn zzz tired', 'ngap,ngap ngu,meo ngap,chan qua,buon ngu qua', 21),
    ('real-cats', 'cat-22-sleepy', 'meme', 'cats', '/stickers/cats/clean/cat-22-sleepy.webp', '/stickers/cats/meme-vi/cat-22-sleepy.webp', '{"vi":"Díp mắt buồn ngủ","en":"Drowsy sleepy","zh":"困得睁不开","ja":"ねむい","ko":"꾸벅꾸벅"}', 'meo dip mat buon ngu drowsy sleepy moon zz', 'dip mat,ngu gat,di ngu,meo ngu,ngu day', 22),
    ('real-cats', 'cat-23-loaf', 'meme', 'cats', '/stickers/cats/clean/cat-23-loaf.webp', '/stickers/cats/meme-vi/cat-23-loaf.webp', '{"vi":"Ổ bánh mì bình thản","en":"Calm loaf","zh":"镇定揣手手","ja":"香箱座り","ko":"식빵 굽기"}', 'meo o banh mi binh than loaf calm bread', 'banh mi,o banh mi,binh than,ngoi yen,loaf', 23),
    ('real-cats', 'cat-24-bedhead', 'meme', 'cats', '/stickers/cats/clean/cat-24-bedhead.webp', '/stickers/cats/meme-vi/cat-24-bedhead.webp', '{"vi":"Mới ngủ dậy","en":"Messy bedhead","zh":"刚睡醒懵圈","ja":"寝起き","ko":"자다 깸"}', 'meo moi ngu day 5% alarm messy bedhead', 'moi ngu day,5%,dau bu,bao thuc,thuc day,sang som', 24),
    ('real-cats', 'cat-25-shout', 'meme', 'cats', '/stickers/cats/clean/cat-25-shout.webp', '/stickers/cats/meme-vi/cat-25-shout.webp', '{"vi":"Kêu gào trời ơi","en":"Shouting meow","zh":"仰天长啸","ja":"にゃー！","ko":"야옹!"}', 'meo keu gao troi oi meomeo shout meow', 'meomeo,keu gao,meo keu,troi oi la troi,meow', 25),
    ('real-cats', 'cat-26-stretch', 'meme', 'cats', '/stickers/cats/clean/cat-26-stretch.webp', '/stickers/cats/meme-vi/cat-26-stretch.webp', '{"vi":"Vươn vai sảng khoái","en":"Big stretch","zh":"伸懒腰","ja":"のびー","ko":"기지개"}', 'meo vuon vai sang khoai duoi stretch yoga', 'vuon vai,duoi,sang khoai,giai lao,stretch', 26),
    ('real-cats', 'cat-27-sniff', 'meme', 'cats', '/stickers/cats/clean/cat-27-sniff.webp', '/stickers/cats/meme-vi/cat-27-sniff.webp', '{"vi":"Dí sát mũi soi","en":"Close-up sniff","zh":"凑近闻闻","ja":"くんくん","ko":"킁킁"}', 'meo di sat mui soi crosshair sniff zoom', 'di sat,soi ky,meo soi,ngui,sniff,zoom', 27),
    ('real-cats', 'cat-28-turnback', 'meme', 'cats', '/stickers/cats/clean/cat-28-turnback.webp', '/stickers/cats/meme-vi/cat-28-turnback.webp', '{"vi":"Ngoảnh lại hết hồn","en":"Startled turn","zh":"回头吓一跳","ja":"振り返り驚き","ko":"화들짝"}', 'meo ngoanh lai het hon ha startled turn', 'het hon,ngoanh lai,giat minh,ha?!,bat thinh linh', 28),
    ('real-cats', 'cat-29-sweet', 'meme', 'cats', '/stickers/cats/clean/cat-29-sweet.webp', '/stickers/cats/meme-vi/cat-29-sweet.webp', '{"vi":"Ngọt lịm tim","en":"Sweet smile","zh":"甜甜微笑","ja":"にっこり","ko":"방긋 미소"}', 'meo ngot lim tim hoa hong rose hearts sweet', 'ngot lim,tang hoa hong,de thuong,iu qua,sweet', 29),
    ('real-cats', 'cat-30-fold', 'meme', 'cats', '/stickers/cats/clean/cat-30-fold.webp', '/stickers/cats/meme-vi/cat-30-fold.webp', '{"vi":"Ngơ ngác tai cụp","en":"Puzzled fold","zh":"懵懵折耳","ja":"きょとん","ko":"어리둥절"}', 'meo ngo ngac tai cup fold puzzled question', 'ngo ngac,tai cup,khong hieu gi,bo ngo,fold', 30)
) AS v(pack_slug, slug, kind, group_key, image_url, meme_vi_url, labels_json, keywords, suggest_phrases, sort_order)
JOIN sticker_packs p ON p.slug = v.pack_slug
ON CONFLICT (slug) DO UPDATE SET
    pack_id = EXCLUDED.pack_id,
    kind = EXCLUDED.kind,
    group_key = EXCLUDED.group_key,
    image_url = EXCLUDED.image_url,
    meme_vi_url = EXCLUDED.meme_vi_url,
    labels_json = EXCLUDED.labels_json,
    keywords = EXCLUDED.keywords,
    suggest_phrases = EXCLUDED.suggest_phrases,
    width = EXCLUDED.width,
    height = EXCLUDED.height,
    is_active = EXCLUDED.is_active,
    sort_order = EXCLUDED.sort_order;
